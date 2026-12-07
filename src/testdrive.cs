// irdeck: set up iRacing's Test Drive screen by name - car, track, track layout and "Disable Car Damage" -
// then launch it. Mapped on the 2026 iRacing UI (2026-10-09):
//   Test Drive dialog: a car card and a track card ("Click the cards to change your selection"). Under each
//   card's picture: unnamed buttons (Car Info, Paint Car / Track Info) and the name as a Text element.
//   Car card -> "Set Car" panel: Search box (Edit), rows are DataItems named after the car with a "Select" cell,
//                and the "Disable Car Damage" switch (a Group whose AutomationId starts with toggle-switch;
//                green when on - it exposes no on/off state, so the colour is read).
//   Track card -> "Set Track" panel: Search box, rows named "<track> button"; their "Select" cell opens a list
//                of layouts (Hyperlinks named after each layout).
//   tdsetup "<car>" "<track>" ["<layout>"] [--damage-off | --damage-on] [--launch]
//   tdfind car|track "<text>"      list what the search shows (7 at most)
//   tdfind layout "<track>"        list the layouts iRacing offers for that track
// Lookups and setup only ever click when the Test Drive dialog (or its Set Car / Set Track panel) is verified on
// screen, and refuse while a sim session is running (the sim covers the UI then, so a click would land on the sim).
// TdWhy holds a plain-English reason for the last failure; My Drive shows it on the deck.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows;
using System.Windows.Automation;

namespace IRDeck
{
    static partial class Program
    {
        sealed class UEl { public AutomationElement E; public string Name; public ControlType Type; public Rect R; public string Id; public bool Owned = true; }

        static string TdWhy = "";   // why the last Test Drive step failed, in plain words

        // AI fixture matching is deliberately text based so saved UIA dumps exercise the same refusal rules.
        static string AiPresetPath { get { return Path.Combine(Dir, "mydrive", "ai-preset.ini"); } }
        static string AiStatusPath { get { return MdPath("ai-status.txt"); } }   // W9-A: the same file MdClearAiStatus clears and irdash reads (<root>\mydrive, also from a key copy)
        static string AiReason = "";
        static void AiFail(string code, string reason)
        {
            AiReason = reason;
            Log("airace: " + reason);
            if (aiRehearse) return;   // a rehearsal (lead's live check) keeps its stops in the log; the deck's AI RACE key stays quiet
            try { Directory.CreateDirectory(Path.GetDirectoryName(AiStatusPath)); File.WriteAllText(AiStatusPath, code); } catch { }
        }
        // ---- W9-A: never press into a paused iRacing app ----
        // 2026-12-04 09:50 and 09:53 (findings-pass-7 section 0): the app (Electron) was paused: renderer idle, screen frozen, and its UI
        // Automation tree a stale snapshot that never changed, so Single Race was pressed into nothing and the stop said UI CHANGED. The app
        // draws its own clock in its top bar (Text "9:53:23 AM" in a Group of the same name): the tree is live only while that clock keeps up.
        const int UiClockLiveSec = 5;          // live: the app clock within this many seconds of the wall clock
        const int UiClockWaitMs = 10000;       // a stale tree gets this long to come alive before START or AGAIN stops
        static readonly Regex UiClockRx = new Regex(@"^(\d{1,2}):(\d\d):(\d\d)[\s  ]*(AM|PM)$", RegexOptions.IgnoreCase);
        static bool aiNoClockLogged;           // "no app clock in the tree" is logged once per run
        // the app clock's words in the tree (the first Text or Group named like "9:53:23 AM"), else null
        static string UiClockText(List<UEl> all)
        {
            if (all == null) return null;
            foreach (UEl u in all)
            {
                if (u == null || (u.Type != ControlType.Text && u.Type != ControlType.Group)) continue;
                string n = (u.Name ?? "").Trim();
                if (UiClockRx.IsMatch(n)) return n;
            }
            return null;
        }
        // seconds the app clock is behind the wall clock (12-hour local time; across midnight too); a clock ahead reads 0; -1 = unreadable
        static int UiClockBehindSec(string clockText, DateTime now)
        {
            Match m = UiClockRx.Match((clockText ?? "").Trim());
            if (!m.Success) return -1;
            int h = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture), mi = int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture), s = int.Parse(m.Groups[3].Value, CultureInfo.InvariantCulture);
            if (h < 1 || h > 12 || mi > 59 || s > 59) return -1;
            int app = ((h % 12) + (m.Groups[4].Value.ToUpperInvariant() == "PM" ? 12 : 0)) * 3600 + mi * 60 + s;
            int wall = (int)Math.Floor(now.TimeOfDay.TotalSeconds);
            int d = ((wall - app) % 86400 + 86400) % 86400;   // 0..86399 behind
            if (d > 43200) d -= 86400;                          // more than 12 h "behind" is a clock ahead
            return d < 0 ? 0 : d;
        }
        // live | stale | none (no readable clock: a login page; treated as live)
        static string UiClockVerdict(string clockText, DateTime now, out int behind)
        {
            behind = clockText == null ? -1 : UiClockBehindSec(clockText, now);
            if (behind < 0) return "none";
            return behind <= UiClockLiveSec ? "live" : "stale";
        }
        // the one line airace start --dry prints
        static string UiTreeLine(string clockText, DateTime now)
        {
            int behind; string v = UiClockVerdict(clockText, now, out behind);
            if (v == "none") return "app tree: no clock";
            return "app tree: " + v + " (clock " + clockText + (v == "stale" ? ", " + behind + " s behind" : "") + ")";
        }
        // ---- W9-A follow-up: the same rule for EVERY press into the iRacing app (10:16-10:19 the mydrive test pressed Test Drive four
        // times and Home twice into the paused app): irdeck Press(Cand), AiPress, TdClick / ClickEl, tdsetup's own invokes, and the entry
        // points tdfind / tdsetup / quitmain, which wait for a live tree like START does.
        const string UiPausedWhy = "The iRacing app is paused.";    // TdWhy: MY DRIVE's search line and the key message
        const string UiPausedWords = "IRACING APP PAUSED";          // HOME's failed phase and the key (AiStopWords says the same)
        // the app clock's words, read cheaply: one cached FindAll of the Text and Group elements (null = none, or the tree did not answer in 5 s)
        static string UiClockNow(AutomationElement window)
        {
            if (window == null) return null;
            List<UEl> found = null;
            RunWithTimeout(delegate
            {
                var l = new List<UEl>();
                try
                {
                    CacheRequest cr = new CacheRequest(); cr.Add(AutomationElement.NameProperty); cr.Add(AutomationElement.ControlTypeProperty);
                    using (cr.Activate())
                    {
                        AutomationElementCollection col = window.FindAll(TreeScope.Descendants, new OrCondition(new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Text), new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.Group)));
                        foreach (AutomationElement e in col) { try { l.Add(new UEl { Name = Clean(e.Cached.Name), Type = e.Cached.ControlType }); } catch { } }
                    }
                }
                catch { }
                found = l;
            }, 5000);
            List<UEl> got = found;
            return got == null ? null : UiClockText(got);
        }
        // a press is allowed (null) or refused (the log line) for this app clock now: refused only when the clock is stale
        static string UiPressGate(string clockText, DateTime now)
        {
            int behind; string v = UiClockVerdict(clockText, now, out behind);
            return v == "stale" ? "press refused: the iRacing app is paused (clock " + behind + " s behind)" : null;
        }
        // "no app clock in the tree" is logged once per run (a login page has none; that is not a stop)
        static void UiNoClockOnce() { if (!aiNoClockLogged) { aiNoClockLogged = true; Log("ui: no app clock in the tree"); } }
        // true unless the tree is a stale snapshot; why = the log's reason when it is
        static bool UiTreeLive(AutomationElement window, out string why)
        {
            why = "";
            if (window == null) return true;
            string clock = UiClockNow(window);
            int behind; string v = UiClockVerdict(clock, DateTime.Now, out behind);
            if (v == "none") { UiNoClockOnce(); return true; }
            if (v == "live") return true;
            why = "the iRacing app is paused: its clock is " + behind + " s behind";
            return false;
        }
        static bool AiTreeLive(AutomationElement window, out string why) { return UiTreeLive(window, out why); }
        // before the first press: a stale tree gets UiClockWaitMs to come alive (polled every 500 ms); tag names the command in the log
        static bool UiAwaitLive(AutomationElement window, string tag, out string why)
        {
            string w;
            if (UiTreeLive(window, out w)) { why = ""; return true; }
            Log(tag + ": " + w + " - waiting up to " + (UiClockWaitMs / 1000) + " s");
            DateTime end = DateTime.UtcNow.AddMilliseconds(UiClockWaitMs); bool live = false;
            while (!live && DateTime.UtcNow < end) { Thread.Sleep(500); live = UiTreeLive(window, out w); }
            Log(tag + ": app clock " + (live ? "live again" : "still stale after " + (UiClockWaitMs / 1000) + " s - nothing pressed"));
            why = live ? "" : w;
            return live;
        }
        static bool AiAwaitLive(AutomationElement window, out string why) { return UiAwaitLive(window, "airace", out why); }
        // the one gate every press calls with the element it is about to press: refused (true) only for an element of the iRacing app while its
        // tree is stale; TdWhy then says so, and the caller fails as it would for a missing control
        static bool UiPressRefused(AutomationElement el)
        {
            int pid = 0;
            try { if (el != null) pid = el.Current.ProcessId; } catch { }
            bool ui = false;
            foreach (Process p in Process.GetProcessesByName("iRacingUI")) if (p.Id == pid) ui = true;
            if (!ui) return false;   // another app's window (or an element that no longer answers): not this rule
            return UiWindowPaused(FindUiWindow());
        }
        // the same for a press by place (TdClick): the iRacing window itself
        static bool UiWindowPaused(AutomationElement window)
        {
            if (window == null) return false;
            string clock = UiClockNow(window);
            string line = UiPressGate(clock, DateTime.Now);
            if (line == null) { if (clock == null) UiNoClockOnce(); return false; }
            TdWhy = UiPausedWhy; Log(line);
            return true;
        }
        // a wait for the page failed: a paused app (stale tree) is the reason, never UI CHANGED
        static int AiStopWaited(string code, string reason, AutomationElement window)
        {
            string why;
            if (!AiTreeLive(window, out why)) return AiStop("APP PAUSED", why + " (" + reason + ")", window);
            return AiStop(code, reason, window);
        }
        // tests: the clock rule from given words, no app. airace clock --fake "<clock>" [--now "<h:mm:ss AM>"] | airace clock --fixture <dump> [--now ...]
        static int AiClockFake(string[] a)
        {
            string clock = null, nowText = null, fixture = null; bool given = false;
            for (int i = 1; i < a.Length; i++)
            {
                if (a[i] == "--fake" && i + 1 < a.Length) { clock = a[++i]; given = true; }
                else if (a[i] == "--now" && i + 1 < a.Length) nowText = a[++i];
                else if (a[i] == "--fixture" && i + 1 < a.Length) fixture = a[++i];
            }
            if (fixture != null)
            {
                if (!File.Exists(fixture)) { Log("airace clock: no fixture " + fixture); return 1; }
                clock = UiFixtureClock(File.ReadAllText(fixture)); given = true;
                Log("airace clock (fixture): " + (clock == null ? "no clock element" : "clock element '" + clock + "'"));
            }
            if (!given) { Log("airace clock: only with --fake \"<clock>\" or --fixture <dump> (START reads the app itself)"); return 1; }
            DateTime now = DateTime.Now; DateTime parsed;
            if (nowText != null)
            {
                if (!DateTime.TryParseExact(nowText.Trim(), new[] { "h:mm:ss tt", "hh:mm:ss tt" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out parsed)) { Log("airace clock: --now must read like 10:01:22 AM"); return 1; }
                now = DateTime.Today.Add(parsed.TimeOfDay);
            }
            int behind; string v = UiClockVerdict(clock, now, out behind);
            Log("airace clock (fake): " + (behind < 0 ? "unreadable" : behind + " s behind") + " - " + (v == "none" ? "no clock (treated as live)" : v));
            Log("airace clock (fake): " + UiTreeLine(clock, now));
            return 0;
        }
        // an elements dump (Type|Name|Id|...) as UEls, enough for UiClockText
        static List<UEl> AiFixtureElements(string dump)
        {
            var list = new List<UEl>();
            foreach (string raw in (dump ?? "").Split('\n'))
            {
                string line = raw.TrimEnd('\r').TrimStart('﻿'); if (line.IndexOf('|') < 0) continue;
                string type = AiLineField(line, 0);
                ControlType ct = type == "Text" ? ControlType.Text : type == "Group" ? ControlType.Group : type == "Button" ? ControlType.Button : type == "Hyperlink" ? ControlType.Hyperlink : type == "Pane" ? ControlType.Pane : ControlType.Custom;
                list.Add(new UEl { Type = ct, Name = AiLineField(line, 1), Id = AiLineField(line, 2) });
            }
            return list;
        }
        static string UiFixtureClock(string dump) { return UiClockText(AiFixtureElements(dump)); }

        static readonly string[] AiSteps = { "race-sessions", "car", "track", "track-options", "time-of-day", "weather", "race-options", "track-conditions", "ai" };
        static bool AiContains(AutomationElement root, string name)
        {
            // iRacing puts icon glyphs in front of link names ("\uE0xx Last Settings"): compare the cleaned name, never the raw one
            try
            {
                AutomationElementCollection all = root.FindAll(TreeScope.Descendants, Condition.TrueCondition);
                foreach (AutomationElement e in all) { try { if (Same(Clean(e.Current.Name), name)) return true; } catch { } }
            }
            catch { }
            return false;
        }
        static AutomationElement AiModal(AutomationElement window)
        {
            AutomationElement title = null;
            try
            {
                AutomationElementCollection all = window.FindAll(TreeScope.Descendants, Condition.TrueCondition);
                foreach (AutomationElement e in all) if (Clean(e.Current.Name).IndexOf("AI Racing", StringComparison.OrdinalIgnoreCase) >= 0) { title = e; break; }
            }
            catch { }
            if (title == null) return null;
            AutomationElement p = title;
            for (int i = 0; i < 12 && p != null; i++)
            {
                if (AiContainsId(p, "create-an-ai-race-modal-wizard") && AiContainsId(p, "wizard-sidebar-link-set-race-sessions") && AiContainsId(p, "wizard-sidebar-link-set-ai")) return p;
                try { p = TreeWalker.ControlViewWalker.GetParent(p); } catch { p = null; }
            }
            return null;
        }
        static bool AiContainsId(AutomationElement root, string idPrefix)
        {
            try
            {
                AutomationElementCollection all = root.FindAll(TreeScope.Descendants, Condition.TrueCondition);
                foreach (AutomationElement e in all) if ((e.Current.AutomationId ?? "").StartsWith(idPrefix, StringComparison.Ordinal)) return true;
            }
            catch { }
            return false;
        }
        static List<UEl> AiElements(AutomationElement root)
        {
            var list = new List<UEl>(); AutomationElementCollection all = null;
            RunWithTimeout(delegate { try { all = root.FindAll(TreeScope.Descendants, Condition.TrueCondition); } catch { } }, 15000);
            if (all == null) return list;
            foreach (AutomationElement e in all)
            {
                try { list.Add(new UEl { E = e, Name = Clean(e.Current.Name), Type = e.Current.ControlType, R = e.Current.BoundingRectangle, Id = e.Current.AutomationId ?? "" }); }
                catch { }
            }
            return list;
        }
        // When the wizard changes under us (2026-11-14: Continue became Next + Update), the log must show what was there to press
        // 2026-11-14 22:41 (deck journey run 5): iRacing's own "Update iRacing" window (optional content updates, one item pre-ticked,
        // buttons Close and "Download 23 KB") opens over the page after the wizard closes. Runs 5-7 showed what it is: Update launches
        // the race, this window is iRacing's content check before the launch, and its Close cancels the launch. Peter 2026-11-15
        // ("Yes, small updates"): the key presses Download when the update is under AiUpdateCapMb; a bigger one stops the key with
        // words on the top screen (CLAUDE.md rule 5: no downloads without his yes). Close is still used for a stale window at the start.
        const double AiUpdateCapMb = 50;
        static DateTime aiUpdaterAt = DateTime.MinValue;
        static string aiUpdaterSeen = "";      // the Download button's words when the window was seen this press ("Download 23 KB"), else ""
        static bool aiUpdaterAccepted;         // Download was pressed this press
        static UEl AiUpdaterDownload(List<UEl> all) { return all.Find(u => u.Type == ControlType.Button && u.Name.StartsWith("Download ", StringComparison.OrdinalIgnoreCase)); }
        // "Download 23 KB" -> 0.02 (MB); -1 when no size can be read (then nothing is downloaded)
        static double AiUpdateMb(string words)
        {
            Match m = Regex.Match(words ?? "", @"(\d[\d.,]*)\s*(B|KB|MB|GB)\b", RegexOptions.IgnoreCase);
            double n; if (!m.Success || !double.TryParse(m.Groups[1].Value.Replace(",", ""), NumberStyles.Float, CultureInfo.InvariantCulture, out n)) return -1;
            string unit = m.Groups[2].Value.ToUpperInvariant();
            return unit == "GB" ? n * 1024 : unit == "MB" ? n : unit == "KB" ? n / 1024 : n / 1024 / 1024;
        }
        // Presses Download when the update is small enough. 0 = no Update window up, 1 = pressed (downloading), 2 = too big or unreadable (not pressed)
        static int AiAcceptUpdater(AutomationElement window)
        {
            try
            {
                UEl dl = AiUpdaterDownload(AiElements(window));
                if (dl == null) return 0;
                aiUpdaterSeen = dl.Name; aiUpdaterAt = DateTime.UtcNow;
                double mb = AiUpdateMb(dl.Name);
                if (mb < 0 || mb > AiUpdateCapMb) { Log("airace: iRacing's Update window is up (" + dl.Name + "): over the " + AiUpdateCapMb + " MB cap, not downloaded"); return 2; }
                Log("airace: iRacing's Update window is up (" + dl.Name + "): pressing Download (Peter 2026-11-15: small updates under " + AiUpdateCapMb + " MB are fine)");
                Say("wait", "IRACING UPDATE FIRST · " + dl.Name.Substring(9).Trim());
                aiAllowDownload = true; try { aiUpdaterAccepted = AiPress(dl); } finally { aiAllowDownload = false; }
                return aiUpdaterAccepted ? 1 : 2;
            }
            catch { return 0; }
        }
        static bool AiDismissUpdater(AutomationElement window)
        {
            try
            {
                if ((DateTime.UtcNow - aiUpdaterAt).TotalSeconds < 5) return false;
                List<UEl> all = AiElements(window);
                UEl dl = AiUpdaterDownload(all);
                if (dl == null) return false;
                UEl close = null; double best = double.MaxValue;
                foreach (UEl u in all)
                {
                    if (u.Type != ControlType.Button || !Same(u.Name, "Close")) continue;
                    double dy = Math.Abs(u.R.Y - dl.R.Y), d = dy + Math.Abs(u.R.X - dl.R.X);
                    if (dy < 20 && d < best) { best = d; close = u; }
                }
                if (close == null) return false;
                aiUpdaterAt = DateTime.UtcNow; aiUpdaterSeen = dl.Name;
                Log("airace: iRacing's Update window is up (" + dl.Name + "): pressing its Close, nothing is downloaded");
                return AiPress(close);
            }
            catch { return false; }
        }

        static void AiLogCandidates(AutomationElement window, string where)
        {
            try
            {
                int n = 0;
                foreach (UEl u in AiElements(window))
                {
                    if (u.Type != ControlType.Hyperlink && u.Type != ControlType.Button && u.Type != ControlType.MenuItem) continue;
                    if (u.Name.Length == 0 || u.Name.Length > 40 || u.R.Width <= 0) continue;
                    bool en = false; try { en = u.E.Current.IsEnabled; } catch { }
                    Log("airace candidate (" + where + "): " + u.Type.ProgrammaticName.Replace("ControlType.", "") + " '" + u.Name + "' [" + (int)u.R.X + "," + (int)u.R.Y + " " + (int)u.R.Width + "x" + (int)u.R.Height + "] enabled=" + en);
                    if (++n >= 40) break;
                }
            }
            catch { }
        }
        // list rows carry iRacing's tags: "[Legacy] BMW Z4 GT3", "New  Aston Martin Valkyrie AMR-LMH" - compare without them
        static string AiRowName(string n)
        {
            n = (n ?? "").Trim();
            if (n.StartsWith("[Legacy]", StringComparison.OrdinalIgnoreCase)) n = n.Substring(8).Trim();
            if (n.StartsWith("New ", StringComparison.OrdinalIgnoreCase)) n = n.Substring(4).Trim();
            return n;
        }
        static UEl AiById(List<UEl> els, string id)
        {
            // the wizard's step links sit in a collapsed sidebar that UIA reports as off screen; they still invoke (2026-10-12 live run)
            return els.Find(u => u.Id == id && u.E.Current.IsEnabled && (!u.E.Current.IsOffscreen || id.StartsWith("wizard-sidebar-link-set-", StringComparison.Ordinal)));
        }
        static UEl AiByName(List<UEl> els, string name, ControlType type)
        {
            List<UEl> matches = els.FindAll(u => AiCandidateMatches("root", "root", u.Type.ProgrammaticName, type.ProgrammaticName, u.Name, name));
            List<UEl> usable = matches.FindAll(u => AiCandidateEligible(u.E.Current.IsEnabled, u.E.Current.IsOffscreen));
            if (usable.Count != 1 && matches.Count != 0)
            {
                StringBuilder b = new StringBuilder("airace survey: ").Append(name).Append(" candidates (eligible=").Append(usable.Count).Append(")");
                foreach (UEl u in matches)
                    b.Append(" | enabled=").Append(u.E.Current.IsEnabled).Append(" offscreen=").Append(u.E.Current.IsOffscreen)
                     .Append(" rect=[").Append(u.R.X).Append(',').Append(u.R.Y).Append(' ').Append(u.R.Width).Append('x').Append(u.R.Height).Append(']');
                Log(b.ToString());
            }
            return usable.Count == 1 ? usable[0] : null;
        }
        static bool AiCandidateEligible(bool enabled, bool offscreen) { return enabled && !offscreen; }
        static bool AiShouldOpenAiPage(bool singleRaceVisible) { return !singleRaceVisible; }
        // The Single Race chooser (id confirm-create-race-modal-modal-dialog; live walk 2026-12-04): "Last Settings | New Race | Close" when a race is
        // stored, "New Race | Back" when it is reached from the Summary's Back. Last Settings is optional; New Race plus Close or Back is the shape.
        static AutomationElement AiChooser(AutomationElement window)
        {
            AutomationElementCollection all = null;
            try { all = window.FindAll(TreeScope.Descendants, Condition.TrueCondition); } catch { }
            if (all == null) return null;
            foreach (AutomationElement e in all)
            {
                try { if ((e.Current.AutomationId ?? "").IndexOf("confirm-create-race-modal-modal-dialog", StringComparison.Ordinal) >= 0) return e; } catch { }
            }
            foreach (AutomationElement e in all)
            {
                try
                {
                    if (!Same(Clean(e.Current.Name), "New Race")) continue;
                    AutomationElement p = e;
                    for (int i = 0; i < 8 && p != null; i++)
                    {
                        if (AiContains(p, "New Race") && (AiContains(p, "Close") || AiContains(p, "Back"))) return p;   // iRacing renamed the chooser's Close to Back (seen 2026-10-11)
                        p = TreeWalker.ControlViewWalker.GetParent(p);
                    }
                }
                catch { }
            }
            return null;
        }
        // The Summary (id test-drive-modal-summary-modal-dialog; live walk 2026-12-04): the wizard's last Continue opens it about 2 s later, and Single Race
        // opens it at once when iRacing has a stored race. It shows the car, the track, the weather, Back and Race. Race is the launch.
        static AutomationElement AiSummary(AutomationElement window)
        {
            try
            {
                foreach (AutomationElement e in window.FindAll(TreeScope.Descendants, Condition.TrueCondition))
                    if ((e.Current.AutomationId ?? "").IndexOf("summary-modal-dialog", StringComparison.OrdinalIgnoreCase) >= 0) return e;
            }
            catch { }
            return null;
        }
        // any "AI Racing" dialog is up (the wizard, the Summary, or one still loading): nothing on the page behind it may be pressed meanwhile
        static bool AiAnyAiModal(AutomationElement window)
        {
            try
            {
                foreach (AutomationElement e in window.FindAll(TreeScope.Descendants, Condition.TrueCondition))
                    if (Clean(e.Current.Name).IndexOf("AI Racing", StringComparison.OrdinalIgnoreCase) >= 0) return true;
            }
            catch { }
            return false;
        }
        // live elements as the fixture lines "Type|Name|Id" (docs\research\ai-*-20261204.txt), so the saved dumps and the live UI share one rule
        static string AiLines(List<UEl> els)
        {
            StringBuilder b = new StringBuilder();
            foreach (UEl u in els) b.Append(u.Type.ProgrammaticName.Replace("ControlType.", "")).Append('|').Append((u.Name ?? "").Replace("|", "/")).Append('|').Append(u.Id ?? "").Append('\n');
            return b.ToString();
        }
        static string AiLineField(string line, int i) { string[] f = line.Split('|'); return i < f.Length ? f[i].Trim() : ""; }
        static bool AiNamesCar(string text, string car)
        {
            if (text.IndexOf(car, StringComparison.OrdinalIgnoreCase) >= 0) return true;
            string[] w = car.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            return w.Length >= 2 && text.IndexOf(w[0], StringComparison.OrdinalIgnoreCase) >= 0 && text.IndexOf(w[w.Length - 1], StringComparison.OrdinalIgnoreCase) >= 0;
        }
        // a Summary dump that shows this car and track: Text "Summary", a Race link, a close-modal Back or Close, and Text lines naming both
        static bool AiFixtureSummary(string dump, string car, string track)
        {
            bool title = false, race = false, back = false, carOk = false, trackOk = false;
            foreach (string raw in (dump ?? "").Split('\n'))
            {
                string line = raw.TrimEnd('\r'); string type = AiLineField(line, 0), name = AiLineField(line, 1), id = AiLineField(line, 2);
                if (type == "Text" && Same(name, "Summary")) title = true;
                if ((type == "Hyperlink" || type == "Button") && Same(name, "Race")) race = true;
                if (type == "Hyperlink" && (Same(name, "Back") || Same(name, "Close")) && id.StartsWith("default-close-modal-btn-", StringComparison.Ordinal)) back = true;
                if (type == "Text" && car.Length > 0 && AiNamesCar(AiRowName(name), car)) carOk = true;
                if (type == "Text" && track.Length > 0 && name.IndexOf(track, StringComparison.OrdinalIgnoreCase) >= 0) trackOk = true;
            }
            return title && race && back && carOk && trackOk;
        }
        // the chooser in any of its forms: a New Race link beside Close or Back, and no Race link (that would be the Summary)
        static bool AiFixtureChooser(string dump)
        {
            bool fresh = false, close = false, race = false;
            foreach (string raw in (dump ?? "").Split('\n'))
            {
                string line = raw.TrimEnd('\r'); string type = AiLineField(line, 0), name = AiLineField(line, 1);
                if (type != "Hyperlink") continue;
                if (Same(name, "New Race")) fresh = true;
                if (Same(name, "Close") || Same(name, "Back")) close = true;
                if (Same(name, "Race")) race = true;
            }
            return fresh && close && !race;
        }
        // the wizard's red Errors banner (id alert-banner-alert_errors, then Text lines "Errors", ":", "Select a car. ..."): its words, or ""
        static string AiFixtureErrors(string dump)
        {
            string[] lines = (dump ?? "").Split('\n');
            for (int i = 0; i < lines.Length; i++)
            {
                if (!AiLineField(lines[i], 2).StartsWith("alert-banner-alert_errors", StringComparison.Ordinal)) continue;
                string best = "";
                for (int j = i; j < lines.Length && j <= i + 8; j++) { string n = AiLineField(lines[j], 1); if (AiLineField(lines[j], 0) == "Text" && n.Length > best.Length) best = n; }
                return best.Length > 12 ? best : "";
            }
            return "";
        }
        static string AiErrorsBanner(AutomationElement root) { try { return root == null ? "" : AiFixtureErrors(AiLines(AiElements(root))); } catch { return ""; } }
        static bool AiSummaryShows(AutomationElement summary, MdCombo combo) { try { return summary != null && combo != null && AiFixtureSummary(AiLines(AiElements(summary)), combo.Car, combo.Track); } catch { return false; } }
        static UEl AiSummaryBack(AutomationElement summary)
        {
            if (summary == null) return null;
            return AiElements(summary).Find(u => u.Type == ControlType.Hyperlink && (Same(u.Name, "Back") || Same(u.Name, "Close")) && u.Id.StartsWith("default-close-modal-btn-", StringComparison.Ordinal));
        }
        static string AiSummaryNames(AutomationElement summary)
        {
            StringBuilder b = new StringBuilder(); int n = 0;
            try { foreach (UEl u in AiElements(summary)) if (u.Type == ControlType.Text && u.Name.Length >= 6 && u.Name.Length <= 40 && u.R.Y > 440 && u.R.Y < 500) { if (n++ > 0) b.Append(" / "); b.Append(u.Name); } } catch { }
            return b.ToString();
        }
        static bool AiPress(UEl u)
        {
            if (u == null || !AiPressAllowed(u.Id, u.Name)) return false;
            if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { Log("airace survey: sim=True immediately before UI press; stopped"); return false; }
            if (UiPressRefused(u.E)) return false;   // W9-A: never into a paused app
            Log("airace press: " + u.Name + (u.Id.Length > 0 ? " [" + u.Id + "]" : ""));
            try { object p; if (u.E.TryGetCurrentPattern(InvokePattern.Pattern, out p)) { ((InvokePattern)p).Invoke(); return true; } } catch { }
            return ClickEl(u);
        }
        static bool aiAllowNew, aiAllowContinue, aiAllowLayout, aiAllowRace, aiAllowDownload, aiSurveyAi, aiApplyOnly, aiRehearse;
        const int AiRehearsed = 100;   // AiFinish: the Summary was verified and closed again, nothing started
        static string aiSurveyName = "";                         // survey-ai: the one control named on the command line that may be pressed right now
        static readonly List<string> aiSurveyPresses = new List<string>();
        static string aiLayoutName = "";
        static bool AiPressAllowed(string id, string name)
        {
            id = id ?? "";
            return id.StartsWith("wizard-sidebar-link-set-", StringComparison.Ordinal)
                || id.StartsWith("default-close-modal-btn-", StringComparison.Ordinal)
                || Same(name, "AI Single Player") || Same(name, "Single Race")
                || Same(name, "Last Settings") || Same(name, "Close") || Same(name, "Back") || Same(name, "Select") || Same(name, "Add a Car")
                || (aiAllowNew && Same(name, "New Race")) || (aiAllowRace && (Same(name, "Race") || Same(name, "Update")))
                || (aiAllowContinue && (Same(name, "Continue") || Same(name, "Next")))   // 2026-11-14: the wizard's steps now end with Next, and Update closes it
                || (aiAllowDownload && name.StartsWith("Download ", StringComparison.OrdinalIgnoreCase))   // 2026-11-15: iRacing's small content update before the launch (AiAcceptUpdater only)
                || (aiAllowLayout && Same(name, aiLayoutName))
                || (aiSurveyName.Length > 0 && Same(name, aiSurveyName));
        }
        static bool AiChooserValid(bool last, bool newRace, bool close)
        {
            return newRace && close;   // 2026-12-04: Last Settings only shows when iRacing has a stored race; New Race beside Close or Back is the chooser
        }
        static bool AiCandidateMatches(string scope, string wantedScope, string type, string wantedType, string name, string wantedName)
        {
            return Same(scope, wantedScope) && Same(type, wantedType) && Same(name, wantedName);
        }
        static bool AiFixtureWizard(string dump)
        {
            bool wizard = false, first = false, last = false;
            foreach (string line in dump.Split('\n')) { if (line.IndexOf("|create-an-ai-race-modal-wizard|", StringComparison.Ordinal) >= 0) wizard = true; if (line.IndexOf("|wizard-sidebar-link-set-race-sessions|", StringComparison.Ordinal) >= 0) first = true; if (line.IndexOf("|wizard-sidebar-link-set-ai|", StringComparison.Ordinal) >= 0) last = true; }
            return wizard && first && last;
        }
        static bool AiFixtureContinue(string dump, bool inModal)
        {
            if (!inModal) return false;
            foreach (string line in dump.Split('\n')) if (line.StartsWith("Hyperlink|") && line.IndexOf("Continue", StringComparison.OrdinalIgnoreCase) >= 0) return true;
            return false;
        }
        static string AiMismatch(bool car, bool track) { return !car ? "CAR NOT FOUND" : (!track ? "TRACK NOT FOUND" : ""); }
        static UEl AiPickRow(AutomationElement modal, string name, bool car, string search = null, Func<List<UEl>, UEl> choose = null)
        {
            if (search == null) search = name;
            if (choose == null) choose = rs => BestRow(rs, u => AiRowName(u.Name), name) ?? BestRow(rs, u => AiRowName(u.Name), name + " button");
            // 2026-10-23: the second AI race in a row shows the car step as "Set Car" with an "Add a Car" button and no car list (the
            // first one shows the list at once). Press it so the list opens; then the normal search below.
            if (car)
                for (int i = 0; i < 12; i++)
                {
                    List<UEl> m0 = AiElements(modal);
                    if (Find(m0, u => u.Id.StartsWith("select-car-id-", StringComparison.Ordinal)) != null) break;
                    UEl add = Find(m0, u => (u.Type == ControlType.Button || u.Type == ControlType.Hyperlink) && Same(u.Name, "Add a Car"));
                    if (add != null) { Log("airace: the car step shows Add a Car - opening the car list"); AiPress(add); break; }
                    Thread.Sleep(250);
                }
            UEl edit = null;
            if (!WaitFor(delegate { edit = null; List<UEl> ms = AiElements(modal); UEl panel = Find(ms, u => u.Id.StartsWith(car ? "select-car-id-" : "select-track-id-", StringComparison.Ordinal)); if (panel == null) return false; foreach (UEl x in ms) if (x.Type == ControlType.Edit && x.Name == "Search" && panel.R.Contains(x.R)) { edit = x; break; } return edit != null; /* three Search boxes exist (page behind, sidebar, this panel): only the one inside the car/track select panel */ }, 8000, 250, "UI CHANGED", car ? "car search" : "track search")) return null;
            // ValuePattern needs no focus or click (the background page has a search box too)
            // iRacing's list only filters on real key presses (a programmatic value is ignored; live 2026-10-12): focus this box and type
            if (!TdFront()) return null; try { edit.E.SetFocus(); } catch { return null; } Thread.Sleep(300);
            SendCombo("ctrl+a", 0); SendCombo("backspace", 0); TypeText(search);
            UEl selected = null;
            bool found = WaitFor(delegate
            {
                List<UEl> current = AiElements(modal);
                // wizard rows: "<icon> Car Name" (Clean strips the icon); a row you can use has a Select link (no Owned flag in this list)
                List<UEl> rows = current.FindAll(u => u.Type == ControlType.DataItem && !Same(u.Name, "Select") && u.R.Y > edit.R.Y && u.R.Y < edit.R.Y + 600);
                UEl row = choose(rows);
                if (row == null) return false;
                // cars have a "Select" link; tracks only a "Select" cell with a layout arrow (live 2026-10-12)
                UEl cell = Find(current, u => u.Type == ControlType.Hyperlink && Same(u.Name, "Select") && Math.Abs(u.R.Y - row.R.Y) < 12)
                        ?? Find(current, u => u.Type == ControlType.DataItem && Same(u.Name, "Select") && Math.Abs(u.R.Y - row.R.Y) < 12);
                if (cell == null) return false;
                if (!AiPress(cell)) return false;
                selected = cell;
                return true;
            }, 12000, 250, car ? "CAR NOT FOUND" : "TRACK NOT FOUND", car ? "car row" : "track row");
            return found ? selected : null;
        }
        static bool WaitFor(Func<bool> condition, int timeoutMs, int stepMs, string reason, string what)
        {
            Stopwatch watch = Stopwatch.StartNew();
            DateTime end = DateTime.UtcNow.AddMilliseconds(timeoutMs);
            bool ready = false;
            do
            {
                try { ready = condition(); } catch { ready = false; }
                if (ready) break;
                if (DateTime.UtcNow >= end) break;
                Thread.Sleep(stepMs);
            } while (true);
            watch.Stop();
            Log("airace wait: " + what + " " + (ready ? "ready" : reason) + " in " + watch.ElapsedMilliseconds + " ms");
            return ready;
        }
        static bool WaitFor(Func<bool> condition, int timeoutMs, int stepMs = 250)
        {
            return WaitFor(condition, timeoutMs, stepMs, "UI CHANGED", "condition");
        }
        static void AiScreenshot(IntPtr hwnd, string file)
        {
            Rect r = AutomationElement.FromHandle(hwnd).Current.BoundingRectangle;
            if (r.Width < 100 || r.Height < 100) throw new Exception("iRacing window has no usable size");
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file)));
            using (System.Drawing.Bitmap b = new System.Drawing.Bitmap((int)r.Width, (int)r.Height))
            using (System.Drawing.Graphics g = System.Drawing.Graphics.FromImage(b)) { g.CopyFromScreen((int)r.X, (int)r.Y, 0, 0, b.Size); b.Save(file, System.Drawing.Imaging.ImageFormat.Png); }
        }
        static void AiDump(AutomationElement modal, string path, string step)
        {
            List<UEl> els = AiElements(modal); StringBuilder b = new StringBuilder();
            b.AppendLine("STEP " + step);
            foreach (UEl u in els)
            {
                string state = ""; object p;
                try { if (u.E.TryGetCurrentPattern(TogglePattern.Pattern, out p)) state += " toggle=" + ((TogglePattern)p).Current.ToggleState; } catch { }
                try { if (u.E.TryGetCurrentPattern(ValuePattern.Pattern, out p)) state += " value=" + ((ValuePattern)p).Current.Value; } catch { }
                try { if (u.E.TryGetCurrentPattern(SelectionItemPattern.Pattern, out p)) state += " selected=" + ((SelectionItemPattern)p).Current.IsSelected; } catch { }
                try { if (u.E.TryGetCurrentPattern(RangeValuePattern.Pattern, out p)) { RangeValuePattern rv = (RangeValuePattern)p; state += " range=" + rv.Current.Minimum + ".." + rv.Current.Maximum + " now=" + rv.Current.Value + " readonly=" + rv.Current.IsReadOnly; } } catch { }
                try { if (u.E.TryGetCurrentPattern(ExpandCollapsePattern.Pattern, out p)) state += " expand=" + ((ExpandCollapsePattern)p).Current.ExpandCollapseState; } catch { }
                b.AppendLine(u.Type.ProgrammaticName + "|" + u.Name.Replace("|", "/") + "|" + u.Id + "|enabled=" + u.E.Current.IsEnabled + state);
            }
            File.AppendAllText(path, b.ToString());
        }
        // iRacing's UI sometimes shows "Something went wrong ... Reset test drive settings / Close" (it did after arrow keys on the skill slider). Close it; never Reset.
        static bool AiCloseErrorDialog(AutomationElement window)
        {
            try
            {
                List<UEl> all = AiElements(window);
                if (!all.Exists(u => u.Name.IndexOf("Something went wrong", StringComparison.OrdinalIgnoreCase) >= 0)) return false;
                UEl reset = all.Find(u => u.Type == ControlType.Hyperlink && u.Name.IndexOf("Reset test drive settings", StringComparison.OrdinalIgnoreCase) >= 0);
                if (reset == null) return false;
                UEl close = all.Find(u => u.Type == ControlType.Hyperlink && Same(u.Name, "Close") && u.R.Y > reset.R.Y && u.R.Y < reset.R.Y + 300);
                if (close == null) return false;
                Log("airace: iRacing showed Something went wrong - closing that box (nothing is reset)");
                bool ok = AiPress(close); Thread.Sleep(600); return ok;
            }
            catch { return false; }
        }
        static void AiCleanup(AutomationElement window)
        {
            string paused;   // W9-A: a paused app gets no presses at all (a press may fire when it wakes)
            if (!AiTreeLive(window, out paused)) { Log("airace: cleanup skipped, the app is paused"); return; }
            AiCloseErrorDialog(window);
            AutomationElement summary = AiSummary(window);
            if (summary != null) { UEl sb = AiSummaryBack(summary); if (sb != null) { AiPress(sb); WaitFor(delegate { return AiSummary(window) == null; }, 5000, 250, "UI CHANGED", "summary close"); } }
            AutomationElement modal = AiModal(window);
            if (modal != null)
            {
                UEl back = AiElements(modal).Find(u => u.Type == ControlType.Hyperlink && u.Id.StartsWith("default-close-modal-btn-") && Same(u.Name, "Back"));
                if (back != null) { AiPress(back); WaitFor(delegate { return AiModal(window) == null; }, 5000, 250, "UI CHANGED", "wizard close"); }
            }
            // Only close a verified chooser; a background page can also contain a Close link.
            AutomationElement chooser = AiChooser(window);
            if (chooser == null) return;
            List<UEl> all = AiElements(chooser);
            bool last = AiByName(all, "Last Settings", ControlType.Hyperlink) != null;
            bool newRace = AiByName(all, "New Race", ControlType.Hyperlink) != null;
            UEl close = AiByName(all, "Close", ControlType.Hyperlink) ?? AiByName(all, "Back", ControlType.Hyperlink);
            if (AiChooserValid(last, newRace, close != null) && close != null) AiPress(close);
        }
        static int CmdAirace(string[] args)
        {
            bool dry = Array.IndexOf(args, "--dry") >= 0, rehearse = Array.IndexOf(args, "--rehearse") >= 0;
            string op = args.Length == 0 ? "start" : args[0].ToLowerInvariant(), output = null;
            MdCombo pick = null;   // --car X --track Y [--layout Z]: a rehearsal or dry run of another race; never a real start (MY DRIVE's pick stays)
            aiAllowNew = false; aiAllowContinue = false;
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i] == "--out" && i + 1 < args.Length) output = args[++i];
                else if ((args[i] == "--car" || args[i] == "--track" || args[i] == "--layout") && i + 1 < args.Length)
                {
                    if (pick == null) pick = new MdCombo();
                    string v = args[++i]; if (args[i - 1] == "--car") pick.Car = v; else if (args[i - 1] == "--track") pick.Track = v; else pick.Layout = v;
                }
                else if (args[i] != "--dry" && args[i] != "--new" && args[i] != "--rehearse") op = args[i].ToLowerInvariant();
            }
            if (args.Length > 0 && args[0].Equals("chain", StringComparison.OrdinalIgnoreCase))
            {
                // W8-D: START's way from the practice car to the race car, as a plan from given facts (tests); START runs the real one itself
                int fi = Array.IndexOf(args, "--fake");
                if (fi < 0) { Log("airace chain: only with --fake (START runs the chain itself)"); return 1; }
                return AiChainFake(args, fi, pick);
            }
            if (args.Length > 0 && args[0].Equals("clock", StringComparison.OrdinalIgnoreCase)) return AiClockFake(args);   // W9-A tests: the paused-app rule from given words
            if (args.Length > 0 && args[0].Equals("record", StringComparison.OrdinalIgnoreCase))
            {
                // W8-E: what an AI weekend's end leaves for AGAIN, from a given outcome (tests); START and AGAIN write it themselves
                int fi = Array.IndexOf(args, "--fake");
                if (fi < 0) { Log("airace record: only with --fake (START and AGAIN write it themselves)"); return 1; }
                return AiRecordFake(args, fi, pick);
            }
            if (pick != null && !(dry || rehearse)) { Log("airace: --car / --track only with --rehearse or --dry"); return 1; }
            if (args.Length > 0 && args[0].Equals("survey-ai", StringComparison.OrdinalIgnoreCase))
            {
                // Reads the wizard's AI Opponents step (AI type, strength / skill range, field size...) and writes it to docs\research\ai-opponents-dump-*.txt.
                // Sets the car and track like AI RACE (the step stays locked until then), opens that step, dumps it, then presses each control named
                // after survey-ai (never Race or Continue) and dumps again, and leaves with Back / Close. Nothing is started or saved. Out of the car only.
                aiSurveyPresses.Clear();
                for (int i = 1; i < args.Length; i++) if (!args[i].StartsWith("--")) aiSurveyPresses.Add(args[i]);
                aiSurveyAi = true;
                try { return CmdAiraceStart(false); } finally { aiSurveyAi = false; aiSurveyName = ""; }
            }
            if (args.Length > 0 && args[0].Equals("apply-level", StringComparison.OrdinalIgnoreCase))
            {
                // Sets the AI Opponents step from ai\level.json exactly as AI RACE does, shows what it reads back, and leaves with Back / Close:
                // nothing is started or saved. For trying the AI LEVEL screen's choice out (out of the car only).
                aiApplyOnly = true;
                try { return CmdAiraceStart(false); } finally { aiApplyOnly = false; }
            }
            // --rehearse (lead's live check, 2026-12-04): the whole journey up to the Summary with the car and track verified; Race is never pressed,
            // the dialogs are closed again and the key says nothing. Not a START for guard.ps1.
            if (op == "start") { if (!dry && !rehearse) MarkStart("airace start"); aiRehearse = rehearse && !dry; if (pick != null) aiComboOverride = pick; try { return CmdAiraceStart(dry); } finally { aiRehearse = false; if (pick != null) aiComboOverride = null; } }   // guard.ps1 sees "about to race" before the sim appears
            // W8-E: AGAIN (HOME's gold button after a quit): the AI weekend he last finished, through Single Race -> Last Settings -> Race
            if (op == "again")
            {
                if (rehearse || pick != null) { Log("airace again: only as it is, or with --dry (START --rehearse checks the same Summary)"); return 1; }
                try { return CmdAiraceAgain(dry); } finally { aiAllowNew = false; aiAllowContinue = false; }
            }
            if (op == "save") { Log("airace save: not available on the New Race path"); return 1; }
            if (op == "dismiss")
            {
                // the lead's hand: close iRacing's own Update window if it is up (journey run 5, 2026-11-14), nothing downloaded
                AutomationElement w = FindUiWindow(); if (w == null) { Log("airace dismiss: iRacing UI not found"); return 2; }
                Log(AiDismissUpdater(w) ? "airace dismiss: pressed the Update window's Close" : "airace dismiss: no Update window up"); return 0;
            }
            if (args.Length > 0 && args[0].Equals("cap", StringComparison.OrdinalIgnoreCase))   // args[0]: the loop above makes op the last word
            {
                // tests: what the key would do with iRacing's Update window saying these words ("Download 23 KB")
                string words = args.Length > 1 ? string.Join(" ", args, 1, args.Length - 1) : "";
                double mb = AiUpdateMb(words);
                Log("airace cap: " + words + " = " + (mb < 0 ? "no size" : mb.ToString("0.###", CultureInfo.InvariantCulture) + " MB") + " -> " + (mb >= 0 && mb <= AiUpdateCapMb ? "download" : "stop") + " (cap " + AiUpdateCapMb + " MB)");
                return 0;
            }
            if (op != "survey") { Log("airace: use start [--dry], again [--dry], survey [--out file] [--dry], dismiss or cap <words>"); return 1; }
            if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { Log("airace survey: sim=True; stopped"); return 3; }
            AutomationElement window = FindUiWindow(); if (window == null) { Log("airace survey: iRacing UI is not up"); return 2; }
            List<UEl> current = AiElements(window);
            if (dry)
            {
                AutomationElement scoped = AiModal(window);
                Log("airace survey --dry: modal=" + (scoped != null) + "; no controls pressed");
                if (scoped != null) foreach (UEl u in AiElements(scoped)) if (u.Id.StartsWith("wizard-sidebar-link-set-")) Log("airace survey --dry: " + u.Id + " enabled=" + u.E.Current.IsEnabled);
                return 0;
            }
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
            string dump = output == null ? Path.Combine(Root, @"docs\research\ai-wizard-dump-" + stamp + ".txt") : Path.GetFullPath(output);
            tdUi = new IntPtr(window.Current.NativeWindowHandle);
            try
            {
                UEl single = AiByName(current, "Single Race", ControlType.Button);
                if (AiShouldOpenAiPage(single != null))
                {
                    UEl ai = AiByName(current, "AI Single Player", ControlType.Hyperlink);
                    if (ai == null || !AiPress(ai)) throw new Exception("AI Single Player link was not uniquely available");
                    if (!WaitFor(delegate { current = AiElements(window); single = AiByName(current, "Single Race", ControlType.Button); return single != null; }, 15000, 250, "UI CHANGED", "Single Race button")) throw new Exception("AI Single Player page did not appear");
                }
                if (single == null || !AiPress(single)) throw new Exception("Single Race chooser was not verified");
                AutomationElement chooser = null, summaryUp = null, modal = null;
                if (!WaitFor(delegate { chooser = AiChooser(window); if (chooser != null) return true; summaryUp = AiSummary(window); return summaryUp != null; }, 15000, 250, "UI CHANGED", "Single Race choices")) throw new Exception("neither the chooser nor the Summary appeared");
                if (chooser == null) { UEl sb = AiSummaryBack(summaryUp); if (sb == null || !AiPress(sb)) throw new Exception("the Summary's Back could not be pressed"); if (!WaitFor(delegate { chooser = AiChooser(window); if (chooser != null) return true; modal = AiModal(window); return modal != null; }, 10000, 250, "UI CHANGED", "Single Race choices")) throw new Exception("nothing followed the Summary's Back"); }
                if (chooser != null)
                {
                    current = AiElements(chooser);
                    UEl last = AiByName(current, "Last Settings", ControlType.Hyperlink), fresh = AiByName(current, "New Race", ControlType.Hyperlink);
                    if (!AiChooserValid(last != null, fresh != null, (AiByName(current, "Close", ControlType.Hyperlink) ?? AiByName(current, "Back", ControlType.Hyperlink)) != null)) throw new Exception("chooser did not contain New Race and Close/Back");
                    UEl openWith = (aiAllowNew || last == null) ? fresh : last;
                    if (!AiPress(openWith)) throw new Exception((openWith == fresh ? "New Race" : "Last Settings") + " could not be pressed");
                    if (!WaitFor(delegate { modal = AiModal(window); return modal != null; }, 15000, 250, "UI CHANGED", "wizard modal")) throw new Exception("AI Racing modal could not be verified");
                }
                File.WriteAllText(dump, "AI wizard survey " + stamp + Environment.NewLine);
                foreach (string id in AiSteps)
                {
                    modal = AiModal(window); if (modal == null) throw new Exception("modal disappeared before " + id);
                    current = AiElements(modal); UEl step = AiById(current, "wizard-sidebar-link-set-" + id);
                    if (step == null) { File.AppendAllText(dump, "STEP " + id + " locked" + Environment.NewLine); continue; }
                    if (!AiPress(step)) throw new Exception("step could not be safely pressed: " + id);
                    Thread.Sleep(350); modal = AiModal(window); if (modal == null) throw new Exception("modal disappeared after " + id);
                    AiDump(modal, dump, id);
                    AiScreenshot(tdUi, Path.Combine(Root, @"tests\shots\ai-survey-" + id + ".png"));
                }
                AiCleanup(window);
                current = AiElements(window);
                if (AiByName(current, "AI Single Player", ControlType.Hyperlink) == null) throw new Exception("UI did not return to AI Single Player page after Back and Close");
                Log("airace survey: saved scoped modal dump " + dump); return 0;
            }
            catch (Exception ex) { Log("airace survey: " + ex.Message); AiCleanup(window); return 1; }
        }

        // ---- AI LEVEL: put the AI Opponents step the way the AI LEVEL screen chose (<root>\ai\level.json, written by dash\src\ailevel.cs) ----
        // What the step looks like (docs\research\ai-opponents-dump-*.txt): an "AI Type" field (Fixed Skill Range or Adaptive AI) and, for Adaptive AI,
        // a "Challenge Level" field (Low / Medium / High). Each is an edit box that opens a menu of items named "<choice> <what it means>".
        sealed class AiChoice { public string Mode = "adaptive", Level = "medium"; public int Min = 60, Max = 85; }
        static AiChoice AiReadChoice()
        {
            AiChoice c = new AiChoice();
            try
            {
                string f = Path.Combine(Root, @"ai\level.json");
                if (!File.Exists(f)) return c;
                string j = File.ReadAllText(f); Match m;
                m = Regex.Match(j, "\"mode\"\\s*:\\s*\"(adaptive|range)\""); if (m.Success) c.Mode = m.Groups[1].Value;
                m = Regex.Match(j, "\"level\"\\s*:\\s*\"(low|medium|high)\""); if (m.Success) c.Level = m.Groups[1].Value;
                m = Regex.Match(j, "\"min\"\\s*:\\s*(\\d{1,3})"); if (m.Success) c.Min = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                m = Regex.Match(j, "\"max\"\\s*:\\s*(\\d{1,3})"); if (m.Success) c.Max = int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
            }
            catch (Exception ex) { Log("airace level: could not read ai\\level.json: " + ex.Message); }
            return c;
        }
        static string AiEditValue(UEl u)
        {
            try { object p; if (u != null && u.E.TryGetCurrentPattern(ValuePattern.Pattern, out p)) return ((ValuePattern)p).Current.Value ?? ""; } catch { }
            return "";
        }
        static UEl AiField(AutomationElement modal, string label)
        {
            return modal == null ? null : AiElements(modal).Find(u => u.Type == ControlType.Edit && Same(u.Name, label));
        }
        // Opens the field's menu and picks the item that starts with `want`; true once the field shows it. Presses only that field and that item.
        static bool AiPickMenu(AutomationElement window, string label, string want)
        {
            for (int attempt = 0; attempt < 3; attempt++)
            {
                UEl field = AiField(AiModal(window), label);
                if (field == null) { Log("airace level: no " + label + " field on the step"); return false; }
                if (AiEditValue(field).StartsWith(want, StringComparison.OrdinalIgnoreCase)) return true;
                bool menuOpen = AiElements(window).Exists(u => u.Type == ControlType.Menu && u.Id.StartsWith("menu-list-", StringComparison.Ordinal));
                if (!menuOpen) { aiSurveyName = field.Name; bool pressed = AiPress(field); aiSurveyName = ""; if (!pressed) return false; }
                UEl item = null;
                if (!WaitFor(delegate { item = AiElements(window).Find(u => u.Type == ControlType.MenuItem && u.Id.StartsWith("menu-list-", StringComparison.Ordinal) && u.Name.StartsWith(want, StringComparison.OrdinalIgnoreCase) && u.E.Current.IsEnabled); return item != null; }, 4000, 200, "UI CHANGED", label + " menu")) continue;
                aiSurveyName = item.Name; bool ok = AiPress(item); aiSurveyName = "";
                if (!ok) continue;
                if (WaitFor(delegate { return AiEditValue(AiField(AiModal(window), label)).StartsWith(want, StringComparison.OrdinalIgnoreCase); }, 4000, 200, "UI CHANGED", label + " value")) return true;
            }
            return false;
        }
        static string AiWord(string s) { return s.Length == 0 ? s : char.ToUpperInvariant(s[0]) + s.Substring(1); }

        // Fixed Skill Range shows one slider with two handles, named "One" (the slowest AI) and "Two" (the fastest), 0 to 125 percent. Each handle can only
        // go as far as the other (One's top is Two's value). Set by value; if the page ignores that, by the handle's own arrow keys.
        static UEl AiThumb(AutomationElement window, string name)
        {
            AutomationElement modal = AiModal(window);
            return modal == null ? null : AiElements(modal).Find(u => u.Type == ControlType.Slider && Same(u.Name, name));
        }
        static double AiThumbValue(UEl u)
        {
            try { object p; if (u != null && u.E.TryGetCurrentPattern(RangeValuePattern.Pattern, out p)) return ((RangeValuePattern)p).Current.Value; } catch { }
            return double.NaN;
        }
        static bool AiSetThumb(AutomationElement window, string name, int want)
        {
            // Dragged with the mouse, the way a person does it. (Setting the value through UI Automation was ignored by the page, and arrow keys on the handle made
            // iRacing's UI show "Something went wrong" - 2026-10-23 - so neither is used.)
            for (int attempt = 0; attempt < 6; attempt++)
            {
                UEl s = AiThumb(window, name); if (s == null) { Log("airace level: no slider handle " + name); return false; }
                double cur = AiThumbValue(s);
                if (Math.Abs(cur - want) < 0.5) return true;
                AutomationElement modal = AiModal(window);
                UEl root = modal == null ? null : AiElements(modal).Find(u => u.Id.StartsWith("slider-root-", StringComparison.Ordinal));
                if (root == null || root.R.Width < 100) { Log("airace level: the skill slider''s track is not showing"); return false; }
                double perUnit = (root.R.Width - s.R.Width) / 125.0;                  // the handle''s centre travels the track minus its own width over 0..125
                int y = (int)(s.R.Y + s.R.Height / 2), fromX = (int)(s.R.X + s.R.Width / 2), toX = (int)Math.Round(fromX + (want - cur) * perUnit);
                if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { Log("airace level: sim=True immediately before a drag; stopped"); return false; }
                if (!UiOwnsPoint(tdUi, fromX, y) || !UiOwnsPoint(tdUi, toX, y)) { Log("airace level: something covers the slider - not dragging"); return false; }
                Log("airace level: dragging handle " + name + " from " + cur + " to " + want + " (" + fromX + " -> " + toX + ")");
                Native.SetCursorPos(fromX, y); Thread.Sleep(150);
                Native.mouse_event(0x02, 0, 0, 0, UIntPtr.Zero); Thread.Sleep(150);
                for (int k = 1; k <= 8; k++) { Native.SetCursorPos(fromX + (toX - fromX) * k / 8, y); Thread.Sleep(30); }
                Thread.Sleep(80);
                Native.mouse_event(0x04, 0, 0, 0, UIntPtr.Zero);
                Thread.Sleep(450);
                if (AiModal(window) == null) { Log("airace level: the wizard is gone after the drag"); try { AiScreenshot(tdUi, Path.Combine(Root, @"tests\shots\ai-thumb-modal-gone.png")); } catch { } return false; }
            }
            UEl last = AiThumb(window, name);
            Log("airace level: handle " + name + " would not settle on " + want + " (reads " + AiThumbValue(last) + ")");
            return false;
        }
        static bool AiSetRange(AutomationElement window, int min, int max)
        {
            UEl one = AiThumb(window, "One"), two = AiThumb(window, "Two");
            if (one == null || two == null) { Log("airace level: the skill range handles are not showing"); return false; }
            double curTwo = AiThumbValue(two);
            // raising the range: the top handle first (the bottom one cannot pass it); lowering it: the bottom one first
            bool ok = (max >= curTwo) ? (AiSetThumb(window, "Two", max) && AiSetThumb(window, "One", min)) : (AiSetThumb(window, "One", min) && AiSetThumb(window, "Two", max));
            return ok;
        }

        // Series-accurate AI start type: standing start for TCR, open-wheel road, Porsche Cup, MX-5/GR86/Clio/Supercars/RX;
        // rolling start + Short Parade Lap for GT3, GT4, GTE, GTP, LMP, IMSA, NASCAR, Oval.
        static bool AiWantsStandingStart(string carName)
        {
            string s = (carName ?? "").ToLowerInvariant();
            if (s.Length == 0) return false;
            // Explicit rolling-start classes first (avoid false positives like "911 GT3 R" vs "911 GT3 Cup")
            if (s.Contains("gt3 cup") || s.Contains("992") || s.Contains("porsche cup")) return true;
            if (s.Contains("gt3") || s.Contains("gt4") || s.Contains("gte") || s.Contains("gtp") || s.Contains("lmp") || s.Contains("nascar") || s.Contains("next gen") || s.Contains("xfinity") || s.Contains("arca") || s.Contains("late model") || s.Contains("truck") || s.Contains("stock car") || s.Contains("hybrid") || s.Contains("963") || s.Contains("499p") || s.Contains("arx-06")) return false;
            string[] standing = {
                "tcr", "touring", "civic type r", "elantra n", "rs 3 lms", "veloster n",
                "formula", "f1", "f3", "f4", "ir-04", "sf23", "super formula", "sf lights", "fr2.0", "fr3.5",
                "w12", "w13", "mp4-30", "skip barber", "ff1600", "vee", "lotus 49", "lotus 79", "usf 2000", "pm-18",
                "mx-5", "miata", "gr86", "clio", "radical", "supercar", "commodore", "gen3", "rallycross", " rx"
            };
            for (int i = 0; i < standing.Length; i++) if (s.Contains(standing[i])) return true;
            return false;
        }

        // Track Options step: enforce series-accurate Standing Start or Rolling Start + Short Parade Lap ON.
        // Never blocks an AI race start if iRacing renames a Track Options control.
        static bool AiApplyStartRules(AutomationElement window, string carName)
        {
            bool standing = AiWantsStandingStart(carName);
            string wantStart = standing ? "Standing" : "Rolling";
            AutomationElement modal = AiModal(window);
            UEl step = modal == null ? null : AiById(AiElements(modal), "wizard-sidebar-link-set-track-options");
            if (step == null || !AiPress(step)) { Log("airace start-rules: Track Options step unavailable - left as-is"); return false; }
            Thread.Sleep(600);
            bool startOk = AiPickMenu(window, "Start Type", wantStart);
            bool paradeOk = true;
            if (!standing)
            {
                // Ensure "Short Parade Lap" toggle switch on the same horizontal row is ON
                modal = AiModal(window);
                if (modal != null)
                {
                    List<UEl> els = AiElements(modal);
                    UEl lbl = els.Find(u => u.Type == ControlType.Text && u.Name.IndexOf("Short Parade Lap", StringComparison.OrdinalIgnoreCase) >= 0 && u.R.Height > 0);
                    if (lbl != null)
                    {
                        double cy = lbl.R.Y + lbl.R.Height / 2.0;
                        UEl sw = null; double bestDx = double.MaxValue;
                        foreach (UEl u in els)
                        {
                            if (!u.Id.StartsWith("toggle-switch", StringComparison.Ordinal) && u.Type != ControlType.CheckBox) continue;
                            if (u.R.X <= lbl.R.X || Math.Abs((u.R.Y + u.R.Height / 2.0) - cy) > 18) continue;
                            double dx = u.R.X - lbl.R.X;
                            if (dx < bestDx) { bestDx = dx; sw = u; }
                        }
                        if (sw != null)
                        {
                            bool? on = DamageSwitchRead(sw);
                            if (on == false)
                            {
                                ClickEl(sw);
                                Thread.Sleep(250);
                                on = DamageSwitchRead(sw);
                            }
                            paradeOk = (on == true);
                        }
                        else paradeOk = false;
                    }
                    else paradeOk = false;
                }
            }
            Log("airace start-rules: car='" + carName + "' -> " + wantStart + " (" + (startOk ? "ok" : "unchanged") + ")" + (standing ? "" : ", Short Parade Lap (" + (paradeOk ? "ON" : "not verified") + ")"));
            return startOk && paradeOk;
        }

        // The whole job: the AI Opponents step set the way the AI LEVEL screen says. false = something did not take (logged; AI RACE says so).
        static bool AiApplyLevel(AutomationElement window)
        {
            if (!File.Exists(Path.Combine(Root, @"ai\level.json"))) { Log("airace level: no choice made on the AI LEVEL screen yet - the step is left the way iRacing has it"); return true; }
            AiChoice c = AiReadChoice();
            string want = c.Mode == "range" ? "skill range " + c.Min + "% to " + c.Max + "%" : "adaptive AI, " + c.Level + " challenge";
            AutomationElement modal = AiModal(window);
            UEl step = modal == null ? null : AiById(AiElements(modal), "wizard-sidebar-link-set-ai");
            if (step == null || !AiPress(step)) { Log("airace level: the AI Opponents step is locked - NOT set (" + want + ")"); return false; }
            Thread.Sleep(700);
            bool ok;
            if (c.Mode == "range") ok = AiPickMenu(window, "AI Type", "Fixed Skill Range") && AiSetRange(window, c.Min, c.Max);
            else ok = AiPickMenu(window, "AI Type", "Adaptive AI") && AiPickMenu(window, "Challenge Level", AiWord(c.Level));
            // read it back from the step itself
            string typeNow = AiEditValue(AiField(AiModal(window), "AI Type")), levelNow = AiEditValue(AiField(AiModal(window), "Challenge Level"));
            double a = AiThumbValue(AiThumb(window, "One")), b = AiThumbValue(AiThumb(window, "Two"));
            Log("airace level: " + (ok ? "set" : "NOT set") + " (" + want + "); the step now shows " + typeNow + (levelNow.Length > 0 ? ", " + levelNow : "") + (!double.IsNaN(a) ? ", skill " + a + "% to " + b + "%" : ""));
            return ok;
        }

        static int AiSurveyAiStep(AutomationElement window)
        {
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture);
            string dump = Path.Combine(Root, @"docs\research\ai-opponents-dump-" + stamp + ".txt");
            try
            {
                File.WriteAllText(dump, "AI Opponents step survey " + stamp + Environment.NewLine);
                AutomationElement modal = AiModal(window);
                UEl step = modal == null ? null : AiById(AiElements(modal), "wizard-sidebar-link-set-ai");
                if (step == null || !AiPress(step)) return AiStop("UI CHANGED", "the AI Opponents step is missing or locked", window);
                Thread.Sleep(900); modal = AiModal(window);
                if (modal == null) return AiStop("UI CHANGED", "the wizard closed", window);
                AiDump(modal, dump, "ai-opponents (as the wizard opens it)");
                try { AiScreenshot(tdUi, Path.Combine(Root, @"tests\shots\ai-opponents-0.png")); } catch { }
                int n = 0; Rect zone = Rect.Empty;     // where a dropdown opened: its choices are drawn outside the wizard's own tree, near the field
                foreach (string asked in aiSurveyPresses)
                {
                    n++;
                    // "Edit:AI Type" = the control of that type with that name (the same words are also plain text on the page)
                    string name = asked, kind = null;
                    Match km = Regex.Match(asked, "^(Edit|Hyperlink|Text|ListItem|DataItem|Group|Button|Slider|MenuItem|Menu):(.+)$");
                    if (km.Success) { kind = "ControlType." + km.Groups[1].Value; name = km.Groups[2].Value; }
                    if (Same(name, "Race") || Same(name, "Continue")) { Log("airace survey-ai: will not press " + name); continue; }
                    modal = AiModal(window); if (modal == null) break;
                    Rect mr = Rect.Empty; try { mr = modal.Current.BoundingRectangle; } catch { }
                    List<UEl> hits = AiElements(window).FindAll(u => (kind == "ControlType.MenuItem" ? u.Name.StartsWith(name, StringComparison.OrdinalIgnoreCase) : Same(u.Name, name)) && (kind == null || u.Type.ProgrammaticName == kind) && u.E.Current.IsEnabled && !u.E.Current.IsOffscreen
                        && (mr.Contains(u.R) || (!zone.IsEmpty && zone.IntersectsWith(u.R))));
                    // a menu choice is often also plain text somewhere: with no type given, take the one that can be pressed
                    if (hits.Count > 1 && kind == null)
                    {
                        List<UEl> pressable = hits.FindAll(u => u.Type != ControlType.Text && u.Type != ControlType.Group && u.Type != ControlType.Pane && u.Type != ControlType.Image);
                        if (pressable.Count == 1) hits = pressable;
                    }
                    if (hits.Count != 1) { Log("airace survey-ai: " + name + " matches " + hits.Count + " controls - skipped"); File.AppendAllText(dump, "SKIPPED " + name + " (" + hits.Count + " matches)" + Environment.NewLine); continue; }
                    aiSurveyName = hits[0].Name; bool ok = AiPress(hits[0]); aiSurveyName = "";
                    if (hits[0].Type == ControlType.Edit) zone = new Rect(hits[0].R.X - 80, hits[0].R.Y - 60, hits[0].R.Width + 500, 760); else zone = Rect.Empty;
                    Thread.Sleep(900); modal = AiModal(window); if (modal == null) break;
                    AiDump(modal, dump, "after pressing " + asked + (ok ? "" : " (the press failed)"));
                    if (!zone.IsEmpty)
                    {
                        // everything drawn around the field (the open dropdown): type | name | id | place, whoever owns it
                        StringBuilder zb = new StringBuilder("ZONE after pressing " + asked + Environment.NewLine);
                        foreach (UEl u in AiElements(window))
                            if (zone.IntersectsWith(u.R) && (u.Type == ControlType.Menu || u.Type == ControlType.MenuItem || u.Type == ControlType.List || u.Type == ControlType.ListItem || u.Id.StartsWith("menu-")))
                                zb.AppendLine("  " + u.Type.ProgrammaticName + "|" + u.Name.Replace("|", "/") + "|" + u.Id + "|[" + (int)u.R.X + "," + (int)u.R.Y + " " + (int)u.R.Width + "x" + (int)u.R.Height + "]");
                        File.AppendAllText(dump, zb.ToString());
                    }
                    try { AiScreenshot(tdUi, Path.Combine(Root, @"tests\shots\ai-opponents-" + n + ".png")); } catch { }
                }
                Log("airace survey-ai: saved " + dump);
                AiCleanup(window);
                return 0;
            }
            catch (Exception ex) { Log("airace survey-ai: " + ex.Message); return AiStop("UI CHANGED", "survey failed", window); }
        }

        static MdCombo aiComboOverride;   // J1: RACE in a Test Drive races the car and track it is driving (never written to MY DRIVE's pick)
        static MdCombo AiCombo()
        {
            if (aiComboOverride != null) return aiComboOverride;
            MdCombo c = MdChosen();
            if (c.Car.Length > 0 && c.Track.Length > 0) return c;
            List<MdCombo> recent = MdRecents(1);
            return recent.Count == 0 ? null : recent[0];
        }

        static int AiStop(string code, string reason, AutomationElement window)
        {
            AiFail(code, "airace stopped: " + reason);
            if (!aiRehearse) { SayNo(AiStopWords(code, reason)); MdPhase("failed", AiStopWords(code, reason)); }   // J1: HOME's button follows it too (not for a rehearsal)
            Log("airace: screen saved to " + SaveSimArea("fail-airace"));   // before the cleanup closes the wizard: what it was showing
            AiCleanup(window);
            return 3;
        }

        // J1: the top-screen words for a stop, short and with no "Ask Claude" or key that does not exist (the long reason stays in irdeck.log)
        static string AiStopWords(string code, string reason)
        {
            Match m = Regex.Match(reason ?? "", @"\(([^)]*\d[^)]*)\)");
            string size = m.Success ? " · " + m.Groups[1].Value.Replace("Download", "").Trim() : "";
            switch (code)
            {
                case "UPDATE NEEDED": return "IRACING NEEDS UPDATE" + size;
                case "UPDATE FAILED": return "IRACING DOWNLOAD FAILED";
                case "CAR NOT FOUND": return "CAR NOT IN IRACING'S LIST";
                case "TRACK NOT FOUND": return "TRACK NOT IN IRACING'S LIST";
                case "NO APP": return "IRACING DID NOT OPEN";
                case "APP PAUSED": return "IRACING APP PAUSED";   // W9-A: the app's own clock stood still; nothing was pressed after that
            }
            if ((reason ?? "").IndexOf("after its update", StringComparison.Ordinal) >= 0) return "IRACING UPDATED · PRESS START AGAIN";
            // the deck reads SUMMARY from the words (aiFailWord), so a Summary mismatch says so; the long reason stays in the log
            return "AI RACE STOPPED · " + ((reason ?? "").IndexOf("Summary", StringComparison.OrdinalIgnoreCase) >= 0 ? "SUMMARY" : code);
        }

        static int CmdAiraceStart(bool dry)
        {
            if (SessionActive() || Process.GetProcessesByName("iRacingSim64DX11").Length != 0) return Refuse("airace start: a session is running", "A SESSION IS RUNNING");
            MdCombo combo = AiCombo();
            if (combo == null || combo.Car.Length == 0 || combo.Track.Length == 0) { AiFail("NO CHOICE", "airace start: no MY DRIVE or last driven car and track"); SayNo("CHOOSE A CAR AND TRACK"); return 3; }
            Log("airace start" + (dry ? " --dry" : "") + ": " + combo.Car + " at " + combo.Track + (combo.Layout.Length > 0 ? " / " + combo.Layout : ""));
            if (dry)
            {
                // W9-A: what START would see in the app's tree (read only, nothing pressed)
                AutomationElement dw = FindUiWindow();
                Log(dw == null ? "app tree: no iRacing app" : UiTreeLine(UiClockNow(dw), DateTime.Now));
                return 0;
            }
            if (!aiRehearse) MdClearAiStatus();   // W9-A: a stop word from an earlier START is never kept (a new failure writes its own)
            // J1: START on the AI RACE screen speaks (irdash runs it with --key ai-race) and HOME's button follows the steps (MdPhase)
            if (!aiRehearse) { Say("wait", "STARTING AI RACE · " + combo.Car + " · " + combo.Track); MdPhase("setup", "Setting up the AI race: " + combo.Car + " at " + combo.Track); }
            if (aiRehearse && FindUiWindow() == null) { Log("airace rehearse: the iRacing app is not open; nothing to rehearse"); return 2; }
            // W3-4 review: START on the AI RACE screen with the iRacing app closed used to stop with "UI CHANGED". Open it first, as GET IN does.
            if (FindUiWindow() == null)
            {
                Log("airace start: the iRacing app is not open - opening the rig first"); Say("wait", "OPENING IRACING", 20000);
                int orc = CmdRigOn(new string[0]);
                if (orc != 0) { AiFail("NO APP", "airace start: the iRacing app did not come up - stopped"); return orc; }
            }
            AutomationElement window = FindUiWindow(); if (window == null) { AiFail("UI CHANGED", "airace start: iRacing UI not found"); return 3; }
            tdUi = new IntPtr(window.Current.NativeWindowHandle);
            string pausedWhy; if (!AiAwaitLive(window, out pausedWhy)) return AiStop("APP PAUSED", pausedWhy, window);   // W9-A: before anything is pressed
            if (AiDismissUpdater(window)) { Thread.Sleep(1500); aiUpdaterSeen = ""; }     // a stale Update window from an earlier launch may sit over the page (journey run 5): closed, not downloaded
            try
            {
                List<UEl> els = AiElements(window);
                UEl single = AiByName(els, "Single Race", ControlType.Button);
                if (single == null)
                {
                    UEl ai = AiByName(els, "AI Single Player", ControlType.Hyperlink);
                    if (ai == null || !AiPress(ai)) return AiStop("UI CHANGED", "AI Single Player is unavailable", window);
                    if (!WaitFor(delegate { els = AiElements(window); single = AiByName(els, "Single Race", ControlType.Button); return single != null; }, 15000, 250, "UI CHANGED", "Single Race button")) return AiStopWaited("UI CHANGED", "AI Single Player page did not appear", window);
                }
                // 2026-12-04 (live walk): Single Race opens the chooser, or straight away the Summary of the race iRacing has stored. When that is already
                // the car and track wanted, the wizard is skipped: Race on the Summary is the launch (the fast path). A chooser or Summary left open
                // from before is used as it is: pressing Single Race under it closes it (rehearsal 03:58).
                AutomationElement chooser = AiChooser(window), summary = AiSummary(window), modal = null; bool skipWizard = false, inWizard = false;
                if (chooser != null || summary != null) Log("airace start: iRacing's " + (chooser != null ? "Single Race chooser" : "Summary") + " is already open: Single Race not pressed");
                else if (single == null || !AiPress(single)) return AiStop("UI CHANGED", "Single Race is unavailable", window);
                if (!WaitFor(delegate { chooser = AiChooser(window); if (chooser != null) return true; summary = AiSummary(window); return summary != null; }, 15000, 250, "UI CHANGED", "Single Race choices")) return AiStopWaited("UI CHANGED", "Single Race choices did not appear", window);
                if (chooser == null && summary != null)
                {
                    if (AiSummaryShows(summary, combo)) { Log("airace start: iRacing's stored race is already " + combo.Car + " at " + combo.Track + ": straight to its Summary"); skipWizard = true; }
                    else
                    {
                        Log("airace start: iRacing's stored race is another one (" + AiSummaryNames(summary) + "): Back, then the wizard");
                        UEl sb = AiSummaryBack(summary);
                        if (sb == null || !AiPress(sb)) return AiStop("UI CHANGED", "the Summary's Back is unavailable", window);
                        // Back leads to the chooser (New Race | Back) or, when the Summary came from Last Settings, into the wizard itself
                        if (!WaitFor(delegate { chooser = AiChooser(window); if (chooser != null) return true; modal = AiModal(window); return modal != null; }, 10000, 250, "UI CHANGED", "Single Race choices")) return AiStopWaited("UI CHANGED", "Single Race choices did not appear after Back", window);
                        inWizard = chooser == null && modal != null;
                    }
                }
                if (!skipWizard && !inWizard)
                {
                    els = AiElements(chooser);
                    UEl last = AiByName(els, "Last Settings", ControlType.Hyperlink), fresh = AiByName(els, "New Race", ControlType.Hyperlink);
                    UEl close = AiByName(els, "Close", ControlType.Hyperlink) ?? AiByName(els, "Back", ControlType.Hyperlink);
                    if (!AiChooserValid(last != null, fresh != null, close != null)) return AiStop("UI CHANGED", "Single Race choices changed", window);
                    if (last != null)
                    {
                        // Last Settings is iRacing's stored race: when it is already the car and track wanted, its Summary's Race is the launch (no wizard)
                        if (!AiPress(last)) return AiStop("UI CHANGED", "Last Settings could not be opened", window);
                        if (!WaitFor(delegate { summary = AiSummary(window); return summary != null; }, 10000, 250, "UI CHANGED", "Last Settings summary")) return AiStopWaited("UI CHANGED", "Last Settings showed no Summary", window);
                        if (AiSummaryShows(summary, combo)) { Log("airace start: Last Settings is already " + combo.Car + " at " + combo.Track + ": its Summary"); skipWizard = true; }
                        else
                        {
                            Log("airace start: Last Settings is another race (" + AiSummaryNames(summary) + "): Back, then New Race");
                            UEl sb = AiSummaryBack(summary);
                            if (sb == null || !AiPress(sb)) return AiStop("UI CHANGED", "the Summary's Back is unavailable", window);
                            // Back from a Last Settings Summary leads into the wizard itself (live walk 2026-12-04), or to the chooser
                            if (!WaitFor(delegate { chooser = AiChooser(window); if (chooser != null) return true; modal = AiModal(window); return modal != null; }, 10000, 250, "UI CHANGED", "Single Race choices")) return AiStopWaited("UI CHANGED", "Single Race choices did not appear after Back", window);
                            inWizard = chooser == null && modal != null;
                            if (!inWizard) { fresh = AiByName(AiElements(chooser), "New Race", ControlType.Hyperlink); if (fresh == null) return AiStop("UI CHANGED", "New Race is missing from the chooser", window); }
                        }
                    }
                    if (!skipWizard && !inWizard)
                    {
                        // only the explicit start path may use New Race
                        aiAllowNew = true; bool opened = AiPress(fresh); aiAllowNew = false;
                        if (!opened) return AiStop("UI CHANGED", "New Race could not be opened", window);
                    }
                }
                if (!skipWizard)
                {
                if (!WaitFor(delegate { modal = AiModal(window); return modal != null; }, 20000, 250, "UI CHANGED", "wizard modal")) return AiStopWaited("UI CHANGED", "AI Racing wizard changed", window);
                els = AiElements(modal);
                UEl carStep = AiById(els, "wizard-sidebar-link-set-car");
                if (carStep == null || !AiPress(carStep)) return AiStop("UI CHANGED", "Your Car step missing", window);
                modal = AiModal(window); UEl pickedCar = AiPickRow(modal, combo.Car, true);
                if (pickedCar == null && LastWord(combo.Car).Length > 0) { modal = AiModal(window); pickedCar = AiPickRow(modal, combo.Car, true, LastWord(combo.Car), rs => SameMakeAndEnd(rs, u => AiRowName(u.Name), combo.Car)); }
                if (pickedCar == null) return AiStop("CAR NOT FOUND", combo.Car + " is unavailable or not owned", window);
                if (combo.Layout.Length > 0)
                {
                    UEl trackStep = AiById(AiElements(modal), "wizard-sidebar-link-set-track"); if (trackStep == null || !AiPress(trackStep)) return AiStop("UI CHANGED", "Tracks step missing", window);
                    modal = AiModal(window); UEl row = AiPickRow(modal, combo.Track, false, null, rs => BestTrackRow(rs, u => AiRowName(u.Name), combo.Track));   // same track-name rule as START
                    if (row == null) row = AiPickRow(modal, combo.Track + " - " + combo.Layout, false);
                    if (row == null) return AiStop("TRACK NOT FOUND", combo.Track + " is unavailable", window);
                    UEl layout = null;
                    // 2026-11-14 (deck-v2-live, fail-airace.png): the layout menu (Full Course / Club / Short) pops up as MenuItems outside the wizard modal's
                    // subtree, so the modal alone never saw it ("layout is unavailable" since 1 Nov): search the whole window, as START does
                    if (!WaitFor(delegate { List<UEl> menus = TdMenuItems(AiElements(window), row); layout = menus.Find(u => Same(u.Name, combo.Layout)); return layout != null; }, 10000, 250, "TRACK NOT FOUND", "track layout"))
                    {
                        foreach (UEl u in AiElements(window))
                            if (u.Type == ControlType.MenuItem || (u.Type == ControlType.Hyperlink && u.R.Y > row.R.Y && u.R.Height < 45))
                                Log("airace layout candidate: " + u.Type.ProgrammaticName + " '" + u.Name + "' [" + (int)u.R.X + "," + (int)u.R.Y + " " + (int)u.R.Width + "x" + (int)u.R.Height + "] (row right " + (int)row.R.Right + ", bottom " + (int)row.R.Bottom + ")");
                        return AiStop("TRACK NOT FOUND", combo.Track + " layout is unavailable", window);
                    }
                    aiLayoutName = combo.Layout; aiAllowLayout = true;
                    bool layoutPressed = AiPress(new UEl { E = layout.E, Id = layout.Id, Name = layout.Name, Type = layout.Type, R = layout.R });
                    aiAllowLayout = false; aiLayoutName = "";
                    if (!layoutPressed) return AiStop("TRACK NOT FOUND", combo.Track + " layout is unavailable", window);
                }
                else
                {
                    UEl trackStep = AiById(AiElements(modal), "wizard-sidebar-link-set-track"); if (trackStep == null || !AiPress(trackStep)) return AiStop("UI CHANGED", "Tracks step missing", window);
                    modal = AiModal(window); if (AiPickRow(modal, combo.Track, false, null, rs => BestTrackRow(rs, u => AiRowName(u.Name), combo.Track)) == null) return AiStop("TRACK NOT FOUND", combo.Track + " is unavailable", window);
                }
                if (aiSurveyAi) return AiSurveyAiStep(window);
                try { AiApplyStartRules(window, combo.Car); } catch (Exception ex) { Log("airace start-rules: " + ex.Message); }
                bool levelSet = AiApplyLevel(window);
                if (aiApplyOnly)
                {
                    string dumpf = Path.Combine(Root, @"docs\research\ai-apply-level-" + DateTime.Now.ToString("yyyyMMdd-HHmmss", CultureInfo.InvariantCulture) + ".txt");
                    try { AiDump(AiModal(window), dumpf, "after apply-level"); AiScreenshot(tdUi, Path.Combine(Root, @"tests\shots\ai-apply-level.png")); } catch { }
                    AiCleanup(window);
                    return levelSet ? 0 : 3;
                }
                if (!levelSet) Say("wait", "AI LEVEL · IRACING'S");
                // Car and track are set: press Continue until the wizard closes (each press moves one step; the last starts the race).
                // The step's elements are replaced after every press, so read them fresh each time and treat a vanished element as "not yet".
                for (int press = 0; press < 12; press++)
                {
                    UEl next = null, update = null; bool closed = false;
                    // 2026-11-14 (deck-v2-live, tests\shots\rework\ai-wizard-survey.txt): the wizard's steps now end with "Next" (greyed on the last step)
                    // and an "Update" link on every step closes the wizard with everything set; "Continue" is gone. Next while it is enabled, else Update.
                    if (!WaitFor(delegate
                    {
                        try
                        {
                            modal = AiModal(window); if (modal == null) { closed = true; return true; }
                            List<UEl> els2 = AiElements(modal);
                            // Update first: every step is already set (car, track, AI), and the last step's Next reports enabled but does nothing
                            // (deck-v2-live 3rd run 14:49: twelve Next presses in 10 s, the sim never started)
                            update = els2.Find(u => { try { return (u.Type == ControlType.Hyperlink || u.Type == ControlType.Button) && Same(u.Name, "Update") && u.E.Current.IsEnabled; } catch { return false; } });
                            if (update == null) next = els2.Find(u => { try { return (u.Type == ControlType.Hyperlink || u.Type == ControlType.Button) && (Same(u.Name, "Continue") || Same(u.Name, "Next")) && u.E.Current.IsEnabled; } catch { return false; } });
                            return next != null || update != null;
                        }
                        catch { return false; }
                    }, 15000, 250, "UI CHANGED", "Continue " + (press + 1)))
                    {
                        AiLogCandidates(window, "step " + (press + 1));
                        return AiStopWaited("UI CHANGED", "Continue missing", window);
                    }
                    if (!closed) { string errs = AiErrorsBanner(modal); if (errs.Length > 0) return AiStop("UI CHANGED", "iRacing's wizard says: " + errs, window); }   // 2026-12-04: a Continue that failed its checks (no car, no track)
                    if (!closed && next == null && update != null)
                    {
                        if (aiRehearse) { Log("airace rehearse: the wizard offers Update, which is the launch: the rehearsal ends here"); AiCleanup(window); return 0; }
                        aiAllowRace = true; bool upd = false; try { upd = AiPress(update); } catch { } aiAllowRace = false;
                        Log("airace start: pressed Update (the wizard's steps are all set)");
                        if (!upd) return AiStop("UI CHANGED", "Update failed", window);
                        if (!WaitFor(delegate { return AiModal(window) == null; }, 10000, 250, "UI CHANGED", "wizard closed after Update")) { AiLogCandidates(window, "after Update"); return AiStop("UI CHANGED", "the wizard stayed open after Update", window); }
                        closed = true;
                    }
                    if (closed)
                    {
                        int fin = AiFinish(window, combo);
                        if (fin == AiRehearsed) return 0;
                        if (fin != 0) return fin;
                        break;
                    }
                    aiAllowContinue = true; bool pressed = false; try { pressed = AiPress(next); } catch { } aiAllowContinue = false;
                    Log("airace start: pressed Continue " + (press + 1));
                    if (!pressed) return AiStop("UI CHANGED", "Continue failed", window);
                    Thread.Sleep(400);   // let the next step render before reading it again (WaitFor then polls)
                }
                }
                if (skipWizard)
                {
                    int fin = AiFinish(window, combo);
                    if (fin == AiRehearsed) return 0;
                    if (fin != 0) return fin;
                }
                return AiLaunchToCar(window, combo);
            }
            catch (Exception ex) { Log("airace start: " + ex.Message); return AiStop("UI CHANGED", "wizard controls changed", window); }
            finally { aiAllowNew = false; aiAllowContinue = false; aiAllowLayout = false; aiLayoutName = ""; }
        }

        // Race is pressed (or the sim is already up): wait for the sim and the session, into the practice car, then on to the race car
        // (W8-D) unless PRACTICE FIRST is on. START and AGAIN (W8-E) share it. Each "done" in the car remembers the weekend for AGAIN.
        static int AiLaunchToCar(AutomationElement window, MdCombo combo)
        {
            if (!WaitFor(delegate { return Process.GetProcessesByName("iRacingSim64DX11").Length != 0; }, 90000, 250, "UI CHANGED", "sim process")) return AiStop("UI CHANGED", "sim did not start", window);
            Say("wait", "AI RACE LOADING"); MdPhase("loading", "iRacing is loading the AI race");
            // the sim needs ~40 s to load the session; CmdGo only works once the session is up (live 2026-10-12: at 2.7 s it said "nothing to start")
            if (!WaitFor(delegate { Tele tl = Tele.Open(); if (tl == null) return false; tl.Dispose(); return true; }, 150000, 500, "UI CHANGED", "session loaded")) return AiStop("UI CHANGED", "session did not load", window);
            Thread.Sleep(2000);
            MdPhase("joining", "Getting in the car");
            int go = CmdGo(); if (go != 0) { Thread.Sleep(3000); go = CmdGo(); }
            // J1: the race is loaded; not getting in is not "That did not work". The key says which key finishes it (amber, no beep).
            if (go != 0 || !WaitFor(delegate { return OnTrack(); }, 120000, 250, "UI CHANGED", "IsOnTrack"))
            {
                RefusalSaid = false; MdPhase("failed", "Loaded, but not in the car yet");
                Log("airace start: loaded, NOT in the car yet");
                return 0;
            }
            // W8-D: in the practice car. START goes on to the race car (one press for the whole AI weekend) unless PRACTICE FIRST is on.
            if (MdPracticeFirst()) { AiDone(combo); Log("airace start: START -> in the car (PRACTICE FIRST: stays in practice)"); return 0; }
            return AiToTheRace(combo);
        }

        // W8-E: the AI weekend reached its car: phase done, and (never for a rehearsal) the car, track and layout AGAIN repeats, with when
        static void AiDone(MdCombo combo)
        {
            if (aiRehearse) return;
            MdClearAiStatus();   // W9-A: the weekend reached its car: no earlier stop word stays behind
            bool rec = combo != null && combo.Car.Length > 0 && combo.Track.Length > 0;
            MdAiDone(rec ? combo : null);
            if (rec) Log("airace: AGAIN remembers " + combo.Car + " at " + combo.Track + (combo.Layout.Length > 0 ? " / " + combo.Layout : ""));
        }

        // W8-E: the AI weekend he last finished (mydrive\state.ini lastAi*), or null when there is none
        static MdCombo AiLastRecord()
        {
            var st = MdState(); MdCombo c = new MdCombo();
            c.Car = Sv(st, "lastAiCar", ""); c.Track = Sv(st, "lastAiTrack", ""); c.Layout = Sv(st, "lastAiLayout", "");
            long at; long.TryParse(Sv(st, "lastAiAt", ""), out at);
            if (c.Car.Length == 0 || c.Track.Length == 0 || at <= 0) return null;
            c.When = new DateTime(at, DateTimeKind.Utc);
            return c;
        }

        // "Lime Rock Park" -> "Lime Rock" for the key line (irdash's ShortTrack rule: the trailing filler words go)
        static readonly string[] AiTrackTail = { "International", "Raceway", "Circuit", "Speedway", "Motorsports", "Motorsport", "Park", "Motor" };
        static string AiTrackShort(string full)
        {
            var words = new List<string>((full ?? "").Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries));
            while (words.Count > 1 && Array.Exists(AiTrackTail, delegate (string t) { return t.Equals(words[words.Count - 1], StringComparison.OrdinalIgnoreCase); })) words.RemoveAt(words.Count - 1);
            return string.Join(" ", words.ToArray());
        }

        // W8-E (findings-pass-6 idea E): AGAIN repeats the AI weekend he last finished. iRacing keeps it as the Single Race chooser's Last
        // Settings, so: the AI Single Player page, Single Race, Last Settings, a Summary that names that car and track, Race; then the same
        // way to the race car as START. No wizard, no AI level (iRacing keeps both). A Summary that names another race, or no Last Settings,
        // stops with START's own words (SUMMARY); START then runs the full wizard path.
        static int CmdAiraceAgain(bool dry)
        {
            if (SessionActive() || Process.GetProcessesByName("iRacingSim64DX11").Length != 0) return Refuse("airace again: a session is running", "A SESSION IS RUNNING");
            MdCombo combo = AiLastRecord();
            if (combo == null) return Refuse("airace again: no AI race finished yet - nothing to repeat", "NO AI RACE TO REPEAT");
            string words = "AGAIN · " + AiTrackShort(combo.Track);
            Log("airace again" + (dry ? " --dry" : "") + ": " + combo.Car + " at " + combo.Track + (combo.Layout.Length > 0 ? " / " + combo.Layout : "") +
                " (finished " + combo.When.ToLocalTime().ToString("dd MMM HH:mm", CultureInfo.InvariantCulture) + ") - says " + words +
                "; Single Race, Last Settings, the Summary must name " + combo.Car + " and " + combo.Track + ", Race, then to the race car (no wizard, no AI level)");
            if (dry) return 0;
            MarkStart("airace again");   // guard.ps1 sees "about to race" before the sim appears
            MdClearAiStatus();   // W9-A: a stop word from an earlier START or AGAIN is never kept
            Say("wait", words); MdPhase("setup", "Again: " + combo.Car + " at " + combo.Track);
            if (FindUiWindow() == null)
            {
                Log("airace again: the iRacing app is not open - opening the rig first"); Say("wait", "OPENING IRACING", 20000);
                int orc = CmdRigOn(new string[0]);
                if (orc != 0) { AiFail("NO APP", "airace again: the iRacing app did not come up - stopped"); MdPhase("failed", AiStopWords("NO APP", "")); return orc; }
            }
            AutomationElement window = FindUiWindow(); if (window == null) { AiFail("UI CHANGED", "airace again: iRacing UI not found"); MdPhase("failed", AiStopWords("UI CHANGED", "iRacing UI not found")); return 3; }
            tdUi = new IntPtr(window.Current.NativeWindowHandle);
            string pausedWhy; if (!AiAwaitLive(window, out pausedWhy)) return AiStop("APP PAUSED", pausedWhy, window);   // W9-A: before anything is pressed
            if (AiDismissUpdater(window)) { Thread.Sleep(1500); aiUpdaterSeen = ""; }
            try
            {
                // a wizard left open would be launched by Update as it stands (AiFinish): closed first, nothing in it is used
                if (AiModal(window) != null) { Log("airace again: the AI Racing wizard was open - closed first"); AiCleanup(window); Thread.Sleep(1000); }
                if (AiChooser(window) == null && AiSummary(window) == null)
                {
                    List<UEl> els = AiElements(window);
                    UEl single = AiByName(els, "Single Race", ControlType.Button);
                    if (single == null)
                    {
                        UEl ai = AiByName(els, "AI Single Player", ControlType.Hyperlink);
                        if (ai == null || !AiPress(ai)) return AiStop("UI CHANGED", "AI Single Player is unavailable", window);
                        if (!WaitFor(delegate { els = AiElements(window); single = AiByName(els, "Single Race", ControlType.Button); return single != null; }, 15000, 250, "UI CHANGED", "Single Race button")) return AiStopWaited("UI CHANGED", "AI Single Player page did not appear", window);
                    }
                }
                // AiFinish's rescue at once: Single Race, the chooser's Last Settings, the Summary checked against the record, Race
                int fin = AiFinish(window, combo, true);
                if (fin != 0) return fin;
                return AiLaunchToCar(window, combo);
            }
            catch (Exception ex) { Log("airace again: " + ex.Message); return AiStop("UI CHANGED", "Last Settings controls changed", window); }
        }

        // tests: what an AI weekend's end leaves for AGAIN (mydrive\state.ini next to this exe), from a given outcome; no sim, no clicks.
        //   airace record --fake done|practice|rehearse|failed --car X --track Y [--layout Z]
        static int AiRecordFake(string[] a, int fi, MdCombo pick)
        {
            string how = a.Length > fi + 1 ? a[fi + 1].ToLowerInvariant() : "";
            if (pick == null || pick.Car.Length == 0 || pick.Track.Length == 0) { Log("airace record --fake needs --car and --track"); return 1; }
            if (how == "failed")
            {
                // AiStop's own words and phase (its screenshot and cleanup need the app): nothing is remembered
                string w = AiStopWords("UI CHANGED", "the Summary shows another race (Mazda MX-5 at Okayama), not " + pick.Car + " at " + pick.Track);
                MdPhase("failed", w); Log("airace record (fake): failed - " + w + "; AGAIN remembers nothing new");
                return 0;
            }
            if (how != "done" && how != "practice" && how != "rehearse") { Log("airace record --fake: done, practice, rehearse or failed"); return 1; }
            bool was = aiRehearse; aiRehearse = how == "rehearse";
            try { AiDone(pick); } finally { aiRehearse = was; }
            Log("airace record (fake): " + how + (how == "rehearse" ? " - a rehearsal writes nothing" : " - phase done"));
            return 0;
        }

        // W8-D (findings-pass-6 idea D): from the practice car to the race car, the RACE key's proven body (CmdRaceNowBody: CmdSkip's
        // rules, the 15 s second Next, SessionNum re-read, at most RaceHopsMax skips, then CmdGo). MY DRIVE's phase is "skipping" on the
        // way and "done" only in the race car. Qualifying is skipped: he starts last (accepted; the AI level adapts).
        //   a) a skip refused or the bar not found: phase failed "In practice, not at the race", amber (no beep); RACE finishes it
        //   b) the race is up but he is not in the car: "Loaded, but not in the car yet" (DRIVE gets him in)
        //   c) GET OUT / QUIT mid-way and the sim left: done, no word
        //   e) a RACE press meanwhile: the named lock Local\irdeck-racenow says "already in progress"
        static int AiToTheRace(MdCombo combo)
        {
            try
            {
                SessSnap s = Snap();
                int hops; string plan = DeckRules.ChainPlan(s.Sessions.ToArray(), s.Num, false, out hops);
                Log("airace start: in the " + (s.Type.Length > 0 ? s.Type : "first session") + " car - " + ChainPlanWords(plan, hops));
                if (plan == "race") { AiDone(combo); Log("airace start: in the race car (the event starts with its race)"); return 0; }
                if (plan == "none" || plan == "far") { AiChainEnd(combo, plan, hops); return 0; }
                MdPhase("skipping", "Skipping"); Say("wait", "SKIPPING", 20000);
                bool quiet = NoBeep; NoBeep = true; int rn;
                try { rn = WithNamedLock("Local\\irdeck-racenow", "racenow", delegate { return CmdRaceNowBody(hops); }); }
                finally { NoBeep = quiet; }
                if (rn == 4) { AiDone(combo); Log("airace start: the RACE key is already taking him to the race - left to it"); return 0; }
                if (!SessionActive()) { RefusalSaid = false; MdPhase("done", ""); Log("airace start: the event ended before the race - nothing more to do"); return 0; }
                SessSnap n = Snap();
                if (!DeckRules.IsRaceType(n.Type))
                {
                    string where = ChainWhere(n.Type);
                    RefusalSaid = false; MdPhase("failed", "In " + where + ", not at the race");
                    Log("airace start: in " + where + ", not at the race - RACE finishes it (rc " + rn + ")");
                    return 0;
                }
                if (rn != 0 || !WaitFor(delegate { return OnTrack(); }, 30000, 250, "UI CHANGED", "IsOnTrack"))
                {
                    RefusalSaid = false; MdPhase("failed", "Loaded, but not in the car yet");
                    Log("airace start: loaded, NOT in the car yet (the race session is up)");
                    return 0;
                }
                AiDone(combo);
                Log("airace start: in the race car");
                return 0;
            }
            catch (Exception ex) { RefusalSaid = false; MdPhase("failed", "In practice, not at the race"); Log("airace start: in practice, not at the race - " + ex.Message); return 0; }
        }
        // W9-A (findings-pass-7 item 4): a chain that finds no race (plan none or far) is never silent. The practice car was reached, so
        // AGAIN remembers the weekend; then phase failed with the reason in numbers and labels, said in amber (no beep): he is in a car he can drive
        static void AiChainEnd(MdCombo combo, string plan, int hops)
        {
            AiDone(combo);
            string end = DeckRules.ChainEndWords(plan, hops);
            MdPhase("failed", end);
            bool hush = NoBeep; NoBeep = true; try { SayNo(end); } finally { NoBeep = hush; }
            Log("airace start: stays in this car - " + end + " (" + ChainPlanWords(plan, hops) + ")");
        }
        static string ChainPlanWords(string plan, int hops)
        {
            if (plan == "race") return "already the race";
            if (plan == "practice") return "PRACTICE FIRST: stays in practice";
            if (plan == "none") return "no race in this event";
            if (plan == "far") return "the race is more than " + DeckRules.RaceHopsMax + " skips away";
            return hops + " skip" + (hops == 1 ? "" : "s") + ", then the race car";
        }
        // the session he was left in, in his words (Lone Qualify = qualifying)
        static string ChainWhere(string type)
        {
            string t = (type ?? "").ToLowerInvariant();
            if (t.IndexOf("qualif", StringComparison.Ordinal) >= 0) return "qualifying";
            if (t.IndexOf("warm", StringComparison.Ordinal) >= 0) return "warm-up";
            return "practice";
        }
        // tests: what START does after the practice car, from given facts (no sim, no clicks). sessions "1:practice,2:qualify,3:race", the
        // session now, PRACTICE FIRST (0|1, default: mydrive\state.ini) and, to rehearse failure c, the skip after which the sim left.
        //   airace chain --fake <num:type,...> <cur> [practice 0|1] [left-after-hop n]
        //   [--car X --track Y]: the weekend AGAIN remembers when the chain finds no race (W9-A)
        static int AiChainFake(string[] a, int fi, MdCombo pick)
        {
            if (a.Length < fi + 3) { Log("airace chain --fake needs <num:type,...> <current num> [practice 0|1] [left-after-hop n]"); return 1; }
            string[] fs = a[fi + 1].Split(',');
            int cur = int.Parse(a[fi + 2], CultureInfo.InvariantCulture);
            bool practice = a.Length > fi + 3 && !a[fi + 3].StartsWith("--") ? a[fi + 3] == "1" : MdPracticeFirst();
            int leftAfter = 0; if (a.Length > fi + 4) int.TryParse(a[fi + 4], NumberStyles.Integer, CultureInfo.InvariantCulture, out leftAfter);
            int hops; string plan = DeckRules.ChainPlan(fs, cur, practice, out hops);
            Log("airace chain (fake): " + ChainPlanWords(plan, hops));
            if (plan == "none" || plan == "far")
            {
                // AiToTheRace's own end (W9-A), for real on this exe's mydrive\state.ini: with --car / --track AGAIN remembers that weekend
                AiChainEnd(pick, plan, hops);
                Log("airace chain (fake): phase failed, says " + DeckRules.ChainEndWords(plan, hops) + " (amber, no beep)");
                return 0;
            }
            if (plan != "skip") { Log("airace chain (fake): phase done in " + (plan == "race" ? "the race car" : "this car")); return 0; }
            Log("airace chain (fake): phase skipping, says Skipping");
            for (int hop = 1; hop <= hops; hop++)
            {
                Log("airace chain (fake): " + DeckRules.ChainHopWords(hop, hops));
                if (hop == leftAfter) { Log("airace chain (fake): the event ended before the race - phase done, no word"); return 0; }
            }
            Log("airace chain (fake): phase joining, then done in the race car");
            return 0;
        }

        // After the wizard's last Continue (or straight from Single Race): wait for the Summary that shows the car and the track, press its Race.
        // 2026-11-15 (journey run 7; Peter "Yes, small updates"): Update IS the launch and iRacing's Update window is its content check, so a small
        // update is accepted here and the sim waited for (up to 4 min); a big one stops the key with words.
        // 2026-12-04 (live walk, A1): the Summary takes about 2 s to appear; the old code pressed Single Race over it after 3 s and iRacing lost the
        // race. Now nothing on the page is pressed while any AI Racing dialog is up, and the rescue (Single Race, then Last Settings) waits for
        // eight quiet seconds with no dialog at all. 0 = the race is launching (Race pressed or the sim already up); AiRehearsed = verified and
        // closed again; anything else = stopped with words.
        static int AiFinish(AutomationElement window, MdCombo combo) { return AiFinish(window, combo, false); }
        // W8-E: rescueNow (AGAIN) starts the quiet time eight seconds in the past, so the rescue (Single Race, then Last Settings) is its first move
        static int AiFinish(AutomationElement window, MdCombo combo, bool rescueNow)
        {
            UEl race = null; AutomationElement summary = null; bool rescued = false, launched = false, tooBig = false, updatedAgain = false, dlFailed = false, wrongRace = false;
            DateTime rescuedAt = DateTime.MinValue, waitFrom = DateTime.UtcNow, loggedAt = DateTime.MinValue, quietSince = rescueNow ? DateTime.UtcNow.AddSeconds(-8) : DateTime.UtcNow;
            string wrong = "";
            WaitFor(delegate
            {
                try
                {
                    if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { launched = true; return true; }
                    if ((DateTime.UtcNow - waitFrom).TotalMilliseconds > (aiUpdaterAccepted ? 240000 : 45000)) return true;   // give up; the words follow below
                    List<UEl> all = AiElements(window);
                    if (AiUpdaterDownload(all) != null)
                    {
                        if (!aiUpdaterAccepted) { if (AiAcceptUpdater(window) == 2) { tooBig = true; return true; } return false; }
                        // journey run 8 (08:22): the window answered "Download failed. Please check that iRacing is running and try again." in red
                        // and kept its Download button; the key waited 4 min for nothing. iRacing's own words end the wait at once.
                        if (all.Exists(u => u.Type == ControlType.Text && u.Name.IndexOf("Download failed", StringComparison.OrdinalIgnoreCase) >= 0)) { dlFailed = true; return true; }
                        if ((DateTime.UtcNow - loggedAt).TotalSeconds > 20) { loggedAt = DateTime.UtcNow; AiLogCandidates(window, "while iRacing downloads"); }   // the log tells what the window shows meanwhile
                        return false;
                    }
                    summary = AiSummary(window);
                    if (summary != null)
                    {
                        quietSince = DateTime.UtcNow;
                        if (!AiSummaryShows(summary, combo)) { wrongRace = true; wrong = AiSummaryNames(summary); return true; }
                        race = AiElements(summary).Find(u => { try { return (u.Type == ControlType.Hyperlink || u.Type == ControlType.Button) && Same(u.Name, "Race") && u.E.Current.IsEnabled; } catch { return false; } });
                        return race != null;
                    }
                    AutomationElement again = AiModal(window);
                    if (again != null)
                    {
                        quietSince = DateTime.UtcNow;
                        // the set-up wizard is open again (Last Settings below reopened it): Update once more is the launch
                        if (!updatedAgain && !aiRehearse)
                        {
                            UEl upd = AiElements(again).Find(u => { try { return (u.Type == ControlType.Hyperlink || u.Type == ControlType.Button) && Same(u.Name, "Update") && u.E.Current.IsEnabled; } catch { return false; } });
                            if (upd != null) { updatedAgain = true; aiAllowRace = true; try { AiPress(upd); } catch { } aiAllowRace = false; Log("airace start: pressed Update again (the wizard came back" + (aiUpdaterAccepted ? " after iRacing's update" : "") + ")"); }
                        }
                        return false;
                    }
                    AutomationElement chooser = AiChooser(window);
                    if (chooser != null)
                    {
                        // the chooser is up: the race just set up is its Last Settings
                        quietSince = DateTime.UtcNow;
                        UEl lastS = AiByName(AiElements(chooser), "Last Settings", ControlType.Hyperlink);
                        if (lastS != null && (DateTime.UtcNow - rescuedAt).TotalSeconds > 3) { rescuedAt = DateTime.UtcNow; Log("airace start: pressing Last Settings (the race just set up)"); AiPress(lastS); }
                        return false;
                    }
                    if (AiAnyAiModal(window)) { quietSince = DateTime.UtcNow; return false; }   // a dialog is still loading: nothing is pressed over it
                    if ((DateTime.UtcNow - quietSince).TotalSeconds < 8) return false;
                    // no dialog for eight seconds: iRacing went back to its page (2026-11-14 23:23, deck journey run 6). Single Race once, then Last Settings above.
                    if (!rescued)
                    {
                        UEl singleRace = AiByName(all, "Single Race", ControlType.Button) ?? AiByName(all, "Single Race", ControlType.Hyperlink);
                        if (singleRace != null) { rescued = true; rescuedAt = DateTime.UtcNow; quietSince = DateTime.UtcNow; Log(rescueNow ? "airace again: opening Single Race for Last Settings" : "airace start: the wizard closed and no Summary came: opening Single Race for Last Settings"); AiPress(singleRace); }
                    }
                    return false;
                }
                catch { return false; }
            }, 250000, 250, "UI CHANGED", "Summary Race");
            if (launched) { Log("airace start: iRacing launched the race after Update" + (aiUpdaterAccepted ? " and its small update (" + aiUpdaterSeen + ")" : "")); return 0; }
            if (tooBig) return AiStop("UPDATE NEEDED", "iRacing asks to download a big update first (" + aiUpdaterSeen + "); not without Peter's yes", window);
            if (dlFailed) return AiStop("UPDATE FAILED", "iRacing's own download failed (" + aiUpdaterSeen + "): its window says Download failed, check that iRacing is running", window);
            if (wrongRace) return AiStop("UI CHANGED", "the Summary shows another race (" + wrong + "), not " + combo.Car + " at " + combo.Track, window);
            if (race == null && aiUpdaterAccepted) { AiLogCandidates(window, "after iRacing's update"); return AiStop("UI CHANGED", "iRacing did not start the race after its update (" + aiUpdaterSeen + ")", window); }
            if (race == null) { AiLogCandidates(window, "after the wizard closed"); return AiStopWaited("UI CHANGED", "Summary did not show the chosen car and track", window); }
            if (aiRehearse)
            {
                Log("airace rehearse: the Summary shows " + combo.Car + " at " + combo.Track + " with its Race control; Race NOT pressed, closing the dialogs");
                UEl back = AiSummaryBack(summary); if (back != null) { AiPress(back); Thread.Sleep(1500); }
                AiCleanup(window);
                return AiRehearsed;
            }
            aiAllowRace = true; bool raced = false; try { raced = AiPress(race); } catch { } aiAllowRace = false;
            Log("airace start: pressed Race on the Summary (" + combo.Car + " at " + combo.Track + ")");
            if (!raced) return AiStop("UI CHANGED", "Race failed", window);
            return 0;
        }

        static List<UEl> UiAll(AutomationElement root)
        {
            var list = new List<UEl>();
            AutomationElementCollection all = null;
            RunWithTimeout(delegate { try { all = root.FindAll(TreeScope.Descendants, System.Windows.Automation.Condition.TrueCondition); } catch { } }, 15000);
            if (all == null) return list;
            foreach (AutomationElement e in all)
            {
                try
                {
                    // Clean drops the icon-font glyphs the UI puts in front of some labels
                    string raw = e.Current.Name ?? "";
                    // a row that starts with the shopping-cart icon glyph is content you do not own
                    var u = new UEl { E = e, Name = Clean(raw), Type = e.Current.ControlType, R = e.Current.BoundingRectangle, Id = e.Current.AutomationId ?? "", Owned = !(raw.Length > 0 && raw[0] >= 0xE000 && raw[0] <= 0xF8FF) };
                    if (!u.R.IsEmpty) list.Add(u);
                }
                catch { }
            }
            return list;
        }

        static IntPtr tdUi = IntPtr.Zero;   // the iRacing UI window while a Test Drive step runs

        // The iRacing UI is the window at that screen point (nothing - Peter's own apps, the Claude window - is covering it).
        static bool UiOwnsPoint(IntPtr uh, int x, int y)
        {
            IntPtr h = Native.WindowFromPoint(new Native.PT { X = x, Y = y });
            return h != IntPtr.Zero && Native.GetAncestor(h, 2) == uh;   // 2 = the top-level window
        }

        // Click only where the iRacing UI really is on top. A window that has come in front since the last step is
        // moved behind it again; if something still covers the spot, nothing is clicked (2026-10-09: the Claude app
        // came up over the dialog in the middle of a search).
        static bool TdClick(int x, int y)
        {
            if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { TdWhy = "A sim session is running."; Log("UI click stopped: sim=True immediately before click"); return false; }
            AutomationElement tw = null; try { tw = tdUi != IntPtr.Zero ? AutomationElement.FromHandle(tdUi) : FindUiWindow(); } catch { }
            if (UiWindowPaused(tw)) return false;   // W9-A: never into a paused iRacing app (TdWhy says so)
            if (tdUi != IntPtr.Zero && !UiOwnsPoint(tdUi, x, y))
            {
                FocusWindow(tdUi); Thread.Sleep(300);
                if (!UiOwnsPoint(tdUi, x, y)) { TdWhy = "Another window is in front of iRacing \u00B7 move it away"; Log("tdsetup: another window (" + ForegroundName() + ") covers the click spot - stopped"); return false; }
            }
            Click(x, y);
            return true;
        }
        static bool ClickEl(UEl u) { return TdClick((int)(u.R.X + u.R.Width / 2), (int)(u.R.Y + u.R.Height / 2)); }

        // Typing only goes to iRacing's own window.
        static bool TdFront()
        {
            if (Process.GetProcessesByName("iRacingSim64DX11").Length != 0) { TdWhy = "A sim session is running."; Log("UI typing stopped: sim=True immediately before typing"); return false; }
            if (IRacingForeground()) return true;
            if (tdUi != IntPtr.Zero) { FocusWindow(tdUi); Thread.Sleep(250); }
            if (IRacingForeground()) return true;
            TdWhy = "Another window is in front of iRacing \u00B7 move it away";
            Log("tdsetup: not typing - " + ForegroundName() + " is in front, not iRacing");
            return false;
        }

        static bool Same(string a, string b) { return string.Equals((a ?? "").Trim(), (b ?? "").Trim(), StringComparison.OrdinalIgnoreCase); }

        // The row for a name in iRacing's pickers. The session info and iRacing's own lists do not always agree: the
        // telemetry says "Porsche 718 Cayman GT4", the list says "Porsche 718 Cayman GT4 Clubsport MR" (2026-10-18:
        // LAST DRIVE stopped with "not in the list"). Exact name first; otherwise the ONE row that starts with the name
        // and a space. Two such rows = stop rather than guess (never the wrong car).
        internal static T BestRow<T>(List<T> rows, Func<T, string> name, string want) where T : class
        {
            T exact = rows.Find(u => Same(name(u), want));
            if (exact != null) return exact;
            string w = (want ?? "").Trim() + " ";
            List<T> longer = rows.FindAll(u => (name(u) ?? "").Trim().StartsWith(w, StringComparison.OrdinalIgnoreCase));
            return longer.Count == 1 ? longer[0] : default(T);
        }
        // Second try when the name finds nothing at all: the telemetry says "Porsche 991 RSR", iRacing "Porsche 911 RSR".
        // Search the last word; take the ONE row with the same make (first word) and the same last word.
        internal static string LastWord(string want) { string[] w = (want ?? "").Trim().Split(' '); return w.Length >= 3 ? w[w.Length - 1] : ""; }
        internal static T SameMakeAndEnd<T>(List<T> rows, Func<T, string> name, string want) where T : class
        {
            string[] w = (want ?? "").Trim().Split(' ');
            if (w.Length < 3) return null;
            string make = w[0] + " ", end = " " + w[w.Length - 1];
            List<T> hit = rows.FindAll(u => { string n = (name(u) ?? "").Trim(); return n.StartsWith(make, StringComparison.OrdinalIgnoreCase) && n.EndsWith(end, StringComparison.OrdinalIgnoreCase); });
            return hit.Count == 1 ? hit[0] : null;
        }
        // Tracks: iRacing's rows are named "<track> button" and its names differ from the session info's ("Nordschleife
        // Industriefahrten" is iRacing's "Nürburgring Nordschleife"; "Road America" may be "Road America - Full Course").
        // Same safe rule as the cars: exact name (accents ignored) first, else the ONE row that starts with the name and a
        // space, else the ONE row that ends with a space and the name; two or none = stop.
        internal static string TrackKey(string n)
        {
            string s = (n ?? "").Trim();
            if (s.EndsWith(" button", StringComparison.OrdinalIgnoreCase)) s = s.Substring(0, s.Length - 7);
            var sb = new System.Text.StringBuilder();
            foreach (char c in s.Normalize(System.Text.NormalizationForm.FormD))
                if (System.Globalization.CharUnicodeInfo.GetUnicodeCategory(c) != System.Globalization.UnicodeCategory.NonSpacingMark) sb.Append(c);
            return sb.ToString().Trim().ToLowerInvariant();
        }
        internal static T BestTrackRow<T>(List<T> rows, Func<T, string> name, string want) where T : class
        {
            string w = TrackKey(want);
            T exact = rows.Find(u => TrackKey(name(u)) == w);
            if (exact != null) return exact;
            List<T> longer = rows.FindAll(u => TrackKey(name(u)).StartsWith(w + " ", StringComparison.Ordinal));
            if (longer.Count == 1) return longer[0];
            if (longer.Count > 1) return default(T);
            List<T> tail = rows.FindAll(u => TrackKey(name(u)).EndsWith(" " + w, StringComparison.Ordinal));
            return tail.Count == 1 ? tail[0] : default(T);
        }
        internal static string TrackKeyName(string picked, string fallback)
        {
            string s = (picked ?? "").Trim();
            if (s.EndsWith(" button", StringComparison.OrdinalIgnoreCase)) s = s.Substring(0, s.Length - 7).Trim();
            return s.Length > 0 ? s : fallback;
        }
        static string PickedName = "";

        // Layout names differ between the session info and iRacing's Test Drive menu: the telemetry says "Sports Car Course",
        // the menu says "Sportscar" (2026-11-01: START stopped at Sonoma with "not offered"). Compare on a key without case,
        // spaces, punctuation and filler words (course, circuit, layout ...).
        internal static string LayoutKey(string s)
        {
            string low = (s ?? "").ToLowerInvariant();
            string k = Regex.Replace(Regex.Replace(low, @"\b(course|circuit|configuration|config|layout|track)\b", ""), "[^a-z0-9]", "");
            return k.Length > 0 ? k : Regex.Replace(low, "[^a-z0-9]", "");
        }

        // The menu entry for a layout: the exact name, else the ONE entry with the same key, else the ONE entry whose key
        // starts with the wanted key (or the other way round). Two candidates = null: stop rather than drive the wrong layout.
        internal static T BestLayout<T>(List<T> items, Func<T, string> name, string want) where T : class
        {
            if ((want ?? "").Trim().Length == 0) return null;
            T exact = items.Find(u => Same(name(u), want));
            if (exact != null) return exact;
            string wk = LayoutKey(want);
            if (wk.Length == 0) return null;
            List<T> same = items.FindAll(u => LayoutKey(name(u)) == wk);
            if (same.Count > 0) return same.Count == 1 ? same[0] : null;
            List<T> near = items.FindAll(u => { string k = LayoutKey(name(u)); return k.Length > 0 && (k.StartsWith(wk) || wk.StartsWith(k)); });
            return near.Count == 1 ? near[0] : null;
        }

        static string TdPickedLayout = "";   // iRacing's menu name of the layout the last tdsetup drove on ("" = not known)

        // Some names cannot be matched by spelling (Sonoma: the session says "Long", the menu has "Cup Long" and "Cup Short").
        // After a START the session info tells which session name the chosen menu entry has; that pair is kept in
        // mydrive\layout-names.tsv (track TAB session name TAB menu name) and used first the next time.
        static string LayoutAlias(string track, string sessionName)
        {
            try
            {
                string f = Path.Combine(Root, @"mydrive\layout-names.tsv");
                if (File.Exists(f))
                    foreach (string l in File.ReadAllLines(f))
                    {
                        string[] p = l.Split('\t');
                        if (p.Length >= 3 && Same(p[0], track) && Same(p[1], sessionName) && p[2].Trim().Length > 0) return p[2].Trim();
                    }
            }
            catch { }
            return sessionName;
        }
        static void LearnLayoutAlias(string track, string sessionName, string menuName)
        {
            if (string.IsNullOrEmpty(track) || string.IsNullOrEmpty(sessionName) || string.IsNullOrEmpty(menuName)) return;
            if (LayoutKey(sessionName) == LayoutKey(menuName) || Same(LayoutAlias(track, sessionName), menuName)) return;
            try
            {
                string f = Path.Combine(Root, @"mydrive\layout-names.tsv");
                Directory.CreateDirectory(Path.GetDirectoryName(f));
                var lines = File.Exists(f) ? new List<string>(File.ReadAllLines(f)) : new List<string>();
                lines.RemoveAll(l => { string[] p = l.Split('\t'); return l.Trim().Length == 0 || (p.Length >= 2 && Same(p[0], track) && Same(p[1], sessionName)); });
                lines.Add(track.Trim() + "\t" + sessionName.Trim() + "\t" + menuName.Trim());
                File.WriteAllText(f, string.Join("\r\n", lines.ToArray()) + "\r\n");
                Log("tdsetup: learned that layout '" + sessionName + "' at " + track + " is '" + menuName + "' in iRacing's menu");
            }
            catch { }
        }

        // Every layout list iRacing shows is kept in mydrive\track-layouts.tsv (track TAB layout | layout ...), keyed by the
        // track name the deck uses, so the deck's LAYOUTS page offers all of a track's layouts, not only the ones driven.
        static void TdRememberLayouts(string track, List<string> names)
        {
            if (string.IsNullOrEmpty(track) || names == null || names.Count == 0) return;
            try
            {
                string f = Path.Combine(Root, @"mydrive\track-layouts.tsv");
                Directory.CreateDirectory(Path.GetDirectoryName(f));
                var lines = File.Exists(f) ? new List<string>(File.ReadAllLines(f)) : new List<string>();
                lines.RemoveAll(l => l.Trim().Length == 0 || l.Split('\t')[0].Equals(track.Trim(), StringComparison.OrdinalIgnoreCase));
                lines.Add(track.Trim() + "\t" + string.Join(" | ", names.ToArray()));
                lines.Sort(StringComparer.OrdinalIgnoreCase);
                File.WriteAllText(f, string.Join("\r\n", lines.ToArray()) + "\r\n");
            }
            catch (Exception ex) { Log("tdsetup: could not save the layouts of " + track + ": " + ex.Message); }
        }

        // iRacing's own long names for the cars the telemetry names shorter. The Test Drive card already shows the last car, in iRacing's
        // words ('Porsche 718 Cayman GT4 Clubsport MR'), so comparing it with the telemetry name made LAST DRIVE open the picker for a car
        // that was already chosen, and the picker's search then found nothing (live 2026-10-19). Seeded from what iRacing showed; every
        // verified pick whose row name differs is learned in irdeck.carnames.tsv. Only a known pair counts: 'BMW M4 GT3' must never
        // pass for 'BMW M4 GT3 EVO'.
        static readonly Dictionary<string, string> CarAlias = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase) { { "Porsche 718 Cayman GT4", "Porsche 718 Cayman GT4 Clubsport MR" } };
        static bool aliasLoaded;
        static void LoadAliases()
        {
            if (aliasLoaded) return; aliasLoaded = true;
            try { string f = Path.Combine(Root, "irdeck.carnames.tsv"); if (File.Exists(f)) foreach (string l in File.ReadAllLines(f)) { string[] p = l.Split('\t'); if (p.Length == 2 && p[0].Length > 0 && p[1].Length > 0) CarAlias[p[0]] = p[1]; } } catch { }
        }
        static void LearnAlias(string want, string shown)
        {
            if (string.IsNullOrEmpty(want) || string.IsNullOrEmpty(shown) || Same(want, shown)) return;
            LoadAliases(); string old; if (CarAlias.TryGetValue(want, out old) && Same(old, shown)) return;
            CarAlias[want] = shown;
            try { File.WriteAllText(Path.Combine(Root, "irdeck.carnames.tsv"), string.Join("\n", System.Linq.Enumerable.Select(CarAlias, kv => kv.Key + "\t" + kv.Value)) + "\n"); } catch { }
        }
        static bool CardIsCar(string card, string want)
        {
            if (Same(card, want)) return true;
            LoadAliases(); string a; return CarAlias.TryGetValue((want ?? "").Trim(), out a) && Same(card, a);
        }

        // A pop-up on top of iRacing's menu (Latest News after a race, 2026-10-19 10:05) hides EVERY control from UI automation: the window
        // then shows only its three title buttons and START fails with 'Test Drive not found'. Esc closes such a pop-up; it is only sent
        // when the tree is that empty, with the iRacing UI window in front, once, and the tree is read again after it.
        static bool ClearBlockingPopup(AutomationElement root)
        {
            List<UEl> els = UiAll(root);
            if (els.Count >= 10) return true;
            Log("popup: iRacing's screen shows only " + els.Count + " controls - a pop-up is in front; pressing Esc once");
            if (!TdFront()) return false;
            SendCombo("esc", 0);
            for (int i = 0; i < 12; i++) { Thread.Sleep(400); els = UiAll(root); if (els.Count >= 10) { Log("popup: closed ("+ els.Count + " controls now)"); return true; } }
            TdWhy = "iRacing has a pop-up over its menu: close it, then press DRIVE.";   // J1: names the key, never "press again"
            Log("popup: still only " + els.Count + " controls after Esc");
            return false;
        }   // the exact name of the row PickRow clicked, to check the card against

        // The cards: the three unnamed "button"s just under the pictures (Car Info, Paint Car, Track Info) anchor
        // everything; the car and track names are the Text elements about 50 px below them.
        sealed class Cards { public UEl CarInfo, TrackInfo, CarName, TrackName, Layout; }

        static Cards ReadCards(List<UEl> els)
        {
            var btns = els.FindAll(u => u.Type == ControlType.Button && u.Name == "button" && u.R.Y < 900);
            if (btns.Count < 3) return null;
            btns.Sort((a, b) => a.R.Y != b.R.Y && Math.Abs(a.R.Y - b.R.Y) > 6 ? a.R.Y.CompareTo(b.R.Y) : a.R.X.CompareTo(b.R.X));
            var row = btns.FindAll(u => Math.Abs(u.R.Y - btns[0].R.Y) < 6);
            if (row.Count < 3) return null;
            var c = new Cards { CarInfo = row[0], TrackInfo = row[2] };
            double ny = c.CarInfo.R.Y + 49;
            // The NEAREST text left of each card's info button is that card's name. The tree also holds the home page behind the
            // dialog: 2026-10-23 (Season 4 build) a news headline sat at the same height further left and was read as the car, so
            // "did the car change?" never saw the new car and LAST DRIVE stopped.
            foreach (var u in els)
            {
                if (Math.Abs(u.R.Y - ny) > 8 || u.Name.Length == 0) continue;
                if (u.Type == ControlType.Text && u.R.X < c.CarInfo.R.X) { if (c.CarName == null || u.R.X > c.CarName.R.X) c.CarName = u; }
                else if (u.Type == ControlType.Text && u.R.X > c.CarInfo.R.X + 100 && u.R.X < c.TrackInfo.R.X) { if (c.TrackName == null || u.R.X > c.TrackName.R.X) c.TrackName = u; }
                else if (u.Type == ControlType.Button && u.R.X > c.TrackInfo.R.X - 150 && u.R.X < c.TrackInfo.R.X + 150) c.Layout = u;
            }
            return c;
        }

        static UEl Find(List<UEl> els, Predicate<UEl> p) { return els.Find(p); }

        // The Test Drive dialog is on screen: its own Last settings / Close / Test Drive links are all there.
        // (2026-10-10: iRacing's UI now calls the Close link "Back"; both count, or START stops with "not showing".)
        static bool DialogOpen(List<UEl> els)
        {
            return Find(els, u => u.Type == ControlType.Hyperlink && u.Name == "Last settings") != null
                && Find(els, u => u.Type == ControlType.Hyperlink && (u.Name == "Close" || u.Name == "Back")) != null
                && Find(els, u => u.Type == ControlType.Hyperlink && u.Name == "Test Drive") != null;
        }

        // Make sure the Set Car (car = true) or Set Track panel is the one showing. A card click toggles its own
        // panel, so the card is only clicked when that panel is not already open - and only while the dialog is up
        // (a click that misses the dialog lands on iRacing's home page: 2026-10-09 it opened the news and a
        // Steam sign-in). Returns the fresh element list, or null when the panel would not open.
        static List<UEl> EnsurePanel(AutomationElement root, bool car)
        {
            string title = car ? "Set Car" : "Set Track";
            List<UEl> els = UiAll(root);
            if (Find(els, u => u.Type == ControlType.Text && u.Name == title) != null) return els;
            if (!DialogOpen(els)) { TdWhy = "The Test Drive window isn't open in iRacing."; Log("tdsetup: the Test Drive dialog is not showing - stopped"); return null; }
            Cards cards = ReadCards(els);
            // 2026-11-01 13:28: the cards were read fine a moment earlier, then this read missed them (iRacing still drawing) and
            // START stopped. Look a few more times before giving up.
            // D5: up to 6 s (UiWait, a look every 300 ms; it was 2.4 s), and the wait is logged; a closed dialog still stops at once
            int waited; bool closed = false;
            if (cards == null)
            {
                cards = UiWait.Until<Cards>(delegate { els = UiAll(root); if (!DialogOpen(els)) { closed = true; return null; } return ReadCards(els); }, UiWait.MaxMs, UiWait.StepMs, out waited, null, null, delegate { return closed; });
                string said = UiWait.Said("tdsetup: the Test Drive cards", waited, cards != null); if (said != null) Log(said);
            }
            if (cards == null) { TdWhy = "iRacing's Test Drive window doesn't look the way it should."; Log("tdsetup: Test Drive cards not found - stopped"); return null; }
            bool clicked = car ? TdClick((int)(cards.CarInfo.R.X - 60), (int)(cards.CarInfo.R.Y - 110)) : TdClick((int)(cards.TrackInfo.R.X - 200), (int)(cards.TrackInfo.R.Y - 110));
            if (!clicked) return null;
            // D5 (the 22:12 failure under load): the panel is looked for every 300 ms for up to 6 s (it was 3.6 s), the wait logged
            closed = false; Thread.Sleep(UiWait.StepMs);
            List<UEl> panel = UiWait.Until<List<UEl>>(delegate
            {
                List<UEl> e = UiAll(root);
                if (Find(e, u => u.Type == ControlType.Text && u.Name == title) != null) return e;
                if (!DialogOpen(e)) closed = true;
                return null;
            }, UiWait.MaxMs, UiWait.StepMs, out waited, null, null, delegate { return closed; });
            string saidP = UiWait.Said("tdsetup: the " + title + " panel", waited, panel != null); if (saidP != null) Log(saidP);
            if (panel != null) return panel;
            TdWhy = "iRacing's " + title + " list didn't open.";
            Log("tdsetup: the " + title + " panel did not open - stopped");
            return null;
        }

        // Search a picker (Set Car / Set Track) and click the Select cell of the row whose name matches.
        static UEl PickRow(AutomationElement root, string search, string rowName, int tries = 20, Func<List<UEl>, UEl> choose = null)
        {
            if (choose == null) choose = rs => BestRow(rs, u => u.Name, rowName);
            List<UEl> els = null; UEl edit = null;
            for (int i = 0; i < 20 && edit == null; i++) { els = UiAll(root); edit = Find(els, u => u.Type == ControlType.Edit && u.Name == "Search"); if (edit == null) Thread.Sleep(300); }
            if (edit == null) { TdWhy = "iRacing's search box didn't appear."; Log("tdsetup: the search box did not appear"); return null; }
            if (!ClickEl(edit)) return null;
            Thread.Sleep(200);
            if (!TdFront()) return null;
            SendCombo("ctrl+a", 0); Thread.Sleep(80); SendCombo("backspace", 0); Thread.Sleep(150);
            TypeText(search);
            for (int i = 0; i < tries; i++)
            {
                Thread.Sleep(400);
                els = UiAll(root);
                // the list is virtual: rows far below exist off-screen until the search has filtered it, so only a
                // row just under the search box counts (clicking an off-screen row does nothing)
                UEl row = choose(els.FindAll(u => u.Owned && u.Type == ControlType.DataItem && !u.Name.StartsWith("Select") && u.R.Y > edit.R.Y && u.R.Y < edit.R.Y + 400));
                if (row == null) continue;
                PickedName = row.Name;
                if (!Same(row.Name, rowName)) Log("tdsetup: '" + rowName + "' is '" + row.Name + "' in iRacing's list");
                UEl sel = Find(els, u => u.Type == ControlType.DataItem && u.Name.StartsWith("Select") && Math.Abs(u.R.Y - row.R.Y) < 4);
                if (sel == null) continue;
                if (!ClickEl(sel)) return null;
                return sel;
            }
            TdWhy = "iRacing's list has no \"" + TrackKeyName(rowName, search) + "\". Not owned, or pick it by hand once.";
            Log("tdsetup: '" + rowName + "' is not in the list (owned? spelt as in iRacing?)");
            return null;
        }

        // W8-D item 3: the damage switch could not be read (not found, not readable, or it did not take): the key says DAMAGE (middle dot) NOT READ once and
        // MY DRIVE notes it (damageSeen=?), so the deck's DAMAGE key never shows a state that was not set. damage= (his choice) is not touched.
        static void TdDamageUnread(bool wantDisabled) { Say("wait", "DAMAGE · NOT READ", 15000); TdDamageSeen(wantDisabled, "?"); }
        // only about his own choice: a FRIENDS start that asked for another setting than MY DRIVE's DAMAGE key leaves that key alone
        static void TdDamageSeen(bool wantDisabled, string seen)
        {
            try { MdUpdate(delegate (Dictionary<string, string> st) { if (Sv(st, "damage", "on") == (wantDisabled ? "off" : "on")) st["damageSeen"] = seen; }); } catch { }
        }
        // a switch's state: its own Toggle state when it has one (a CheckBox), else its colour (green = on)
        static bool? DamageSwitchRead(UEl sw)
        {
            try { object p; if (sw.E != null && sw.E.TryGetCurrentPattern(TogglePattern.Pattern, out p)) { ToggleState t = ((TogglePattern)p).Current.ToggleState; if (t != ToggleState.Indeterminate) return t == ToggleState.On; } } catch { }
            return DamageSwitchOn(sw);
        }
        // the Set Car panel's elements as plain rows (Type, Name, Id, place), one per element in the same order; tests build them from dumps
        sealed class TdRow { public string Type = "", Name = "", Id = ""; public double X, Y, W, H; }
        static List<TdRow> TdRowsOf(List<UEl> els)
        {
            var rows = new List<TdRow>();
            foreach (UEl u in els) rows.Add(new TdRow { Type = u.Type.ProgrammaticName.Replace("ControlType.", ""), Name = u.Name ?? "", Id = u.Id ?? "", X = u.R.X, Y = u.R.Y, W = u.R.Width, H = u.R.Height });
            return rows;
        }
        // a dump "Type|Name|Id|x,y,w,h" per line (docs\research, tests\fixtures)
        static List<TdRow> TdRowsOf(string dump)
        {
            var rows = new List<TdRow>();
            foreach (string raw in (dump ?? "").Split('\n'))
            {
                string line = raw.TrimEnd('\r'); if (line.Length == 0) continue;
                string[] f = line.Split('|'); if (f.Length < 3) continue;
                TdRow r = new TdRow { Type = f[0].Trim(), Name = f[1].Trim(), Id = f[2].Trim() };
                string[] p = f.Length > 3 ? f[3].Split(',') : new string[0];
                if (p.Length == 4) { double.TryParse(p[0], NumberStyles.Float, CultureInfo.InvariantCulture, out r.X); double.TryParse(p[1], NumberStyles.Float, CultureInfo.InvariantCulture, out r.Y); double.TryParse(p[2], NumberStyles.Float, CultureInfo.InvariantCulture, out r.W); double.TryParse(p[3], NumberStyles.Float, CultureInfo.InvariantCulture, out r.H); }
                rows.Add(r);
            }
            return rows;
        }
        static bool TdSwitchLike(TdRow r) { return (r.Type == "Group" || r.Type == "CheckBox" || r.Type == "Button") && r.W > 0 && r.W <= 90 && r.H > 0 && r.H <= 45; }
        static bool TdNamesDamage(string s) { return (s ?? "").IndexOf("damage", StringComparison.OrdinalIgnoreCase) >= 0; }
        // which row is the damage switch: the toggle-switch id (the October UI), a switch named for damage, or the small switch on the row of
        // the label that names damage (to its right, the nearest). -1 = none; how = "id", "name" or "label 'Disable Car Damage'".
        static int TdDamageIndex(List<TdRow> rows, out string how)
        {
            how = "";
            for (int i = 0; i < rows.Count; i++) if (rows[i].Id.StartsWith("toggle-switch", StringComparison.Ordinal)) { how = "id"; return i; }
            for (int i = 0; i < rows.Count; i++) if ((rows[i].Type == "CheckBox" || rows[i].Type == "Button") && TdNamesDamage(rows[i].Name)) { how = "name"; return i; }
            foreach (TdRow l in rows)
            {
                if (l.Type != "Text" || !TdNamesDamage(l.Name) || l.H <= 0) continue;
                double cy = l.Y + l.H / 2; int best = -1; double bestDx = double.MaxValue;
                for (int j = 0; j < rows.Count; j++)
                {
                    TdRow r = rows[j];
                    if (!TdSwitchLike(r) || Math.Abs(r.Y + r.H / 2 - cy) > 14) continue;
                    double dx = r.X - (l.X + l.W);
                    if (dx < -10 || dx > 500 || dx >= bestDx) continue;
                    best = j; bestDx = dx;
                }
                if (best >= 0) { how = "label '" + l.Name + "'"; return best; }
            }
            return -1;
        }
        // one log line when nothing was found: what names damage, what could be a switch, else the panel's first words
        static string TdDamageCandidates(List<TdRow> rows)
        {
            var c = new List<string>();
            foreach (TdRow r in rows)
                if (TdNamesDamage(r.Name) || r.Id.IndexOf("toggle", StringComparison.OrdinalIgnoreCase) >= 0 || r.Id.IndexOf("switch", StringComparison.OrdinalIgnoreCase) >= 0 || r.Type == "CheckBox")
                    c.Add(r.Type + " '" + r.Name + "'" + (r.Id.Length > 0 ? " id=" + (r.Id.Length > 24 ? r.Id.Substring(0, 24) : r.Id) : "") + " [" + (int)r.X + "," + (int)r.Y + " " + (int)r.W + "x" + (int)r.H + "]");
            if (c.Count == 0)
                foreach (TdRow r in rows)
                {
                    // every pill-shaped switch (iRacing's toggles are 36x19 and 29x15) with the words on its row to its left (its label)
                    if (c.Count >= 20 || (r.Type != "Group" && r.Type != "CheckBox") || r.W < 24 || r.W > 48 || r.H < 12 || r.H > 24 || r.W / r.H < 1.6 || r.W / r.H > 2.6) continue;
                    TdRow lab = null;
                    foreach (TdRow l in rows) if (l.Type == "Text" && Regex.IsMatch(l.Name, "[A-Za-z0-9]") && Math.Abs(l.Y + l.H / 2 - (r.Y + r.H / 2)) <= 14 && l.X + l.W <= r.X + 10 && r.X - (l.X + l.W) < 500 && (lab == null || l.X > lab.X)) lab = l;
                    if (lab != null) c.Add(r.Type + " [" + (int)r.X + "," + (int)r.Y + " " + (int)r.W + "x" + (int)r.H + "] beside '" + lab.Name + "'");
                }
            if (c.Count > 20) c = c.GetRange(0, 20);
            return (c.Count == 0 ? "none" : string.Join("; ", c.ToArray())) + " (" + rows.Count + " elements)";
        }
        // tests: the damage switch in a dump: "how x,y" or "" (and the candidates line when not found)
        static string TdFixtureDamage(string dump)
        {
            List<TdRow> rows = TdRowsOf(dump); string how; int i = TdDamageIndex(rows, out how);
            return i < 0 ? "none: " + TdDamageCandidates(rows) : how + " " + (int)rows[i].X + "," + (int)rows[i].Y;
        }

        // The damage switch is green when on. Returns null when it is not on screen.
        static bool? DamageSwitchOn(UEl sw)
        {
            try
            {
                using (var bmp = new System.Drawing.Bitmap((int)sw.R.Width, (int)sw.R.Height))
                {
                    using (var g = System.Drawing.Graphics.FromImage(bmp)) g.CopyFromScreen((int)sw.R.X, (int)sw.R.Y, 0, 0, bmp.Size);
                    int green = 0;
                    for (int x = 0; x < bmp.Width; x += 2) { var p = bmp.GetPixel(x, bmp.Height / 2); if (p.G > 170 && p.R < 170 && p.B < 140) green++; }
                    return green > bmp.Width / 6;
                }
            }
            catch { return null; }
        }

        // The iRacing UI brought up on the Test Drive dialog (restored, in front, dialog verified). Returns the element
        // list, or null with TdWhy set. The sidebar button toggles the dialog, so it is only pressed when the dialog is closed.
        static List<UEl> TdOpenDialog(AutomationElement root, string who)
        {
            IntPtr uh = new IntPtr(root.Current.NativeWindowHandle);
            tdUi = uh;
            if (Native.IsIconic(uh)) Native.ShowWindow(uh, 9);
            FocusWindow(uh);
            List<UEl> els = UiAll(root);
            Predicate<UEl> isLast = u => u.Type == ControlType.Hyperlink && u.Name == "Last settings";
            if (Find(els, isLast) == null)
            {
                CmdNav(new string[] { "--button", "Test Drive" });
                for (int i = 0; i < 20 && Find(els, isLast) == null; i++) { Thread.Sleep(400); els = UiAll(root); }
            }
            if (!DialogOpen(els)) { TdWhy = "The Test Drive window won't open in iRacing."; Log(who + ": the Test Drive dialog did not open - stopped"); return null; }
            return els;
        }

        // The rows the picker's list shows (names only). Only rows just under the search box and inside the window count:
        // the list is virtual and keeps rows far off screen.
        static List<string> TdRows(AutomationElement root, List<UEl> els, UEl edit)
        {
            var names = new List<string>();
            double bottom = double.MaxValue;
            try { bottom = root.Current.BoundingRectangle.Bottom + 4; } catch { }
            foreach (var u in els)
            {
                if (u.Type != ControlType.DataItem || u.R.Y <= edit.R.Y || u.R.Bottom > bottom || u.Name.Length < 2 || u.Name.StartsWith("Select") || u.R.Width < 300) continue;
                if (u.Name == "Car Name" || u.Name == "Track Name" || !u.Owned) continue;
                string n = u.Name.EndsWith(" button") ? u.Name.Substring(0, u.Name.Length - 7) : u.Name;
                if (!names.Contains(n)) names.Add(n);
            }
            return names;
        }

        // Types `text` into the Set Car / Set Track search box and returns what the list then shows (up to `max`).
        // kind = "car" | "track". Returns null (TdWhy says why) when it could not look.
        static List<string> TdLookup(string kind, string text, int max)
        {
            TdWhy = "";
            if (SessionActive()) { TdWhy = "A session is running. Get out of it first."; Log("tdfind: a session is running - stopped"); return null; }
            AutomationElement root = FindUiWindow();
            if (root == null) { TdWhy = "The iRacing screen isn't open (press HOME)."; Log("tdfind: iRacing UI is not running"); return null; }
            if (!TdAppLive(root, "tdfind")) return null;   // W9-A: before the first press
            List<UEl> els = TdOpenDialog(root, "tdfind"); if (els == null) return null;
            els = EnsurePanel(root, kind == "car"); if (els == null) return null;
            // D5 (2026-12-03 22:12, "no search box" under load): look again every 300 ms for up to 6 s before giving up, the wait logged
            int waited; List<UEl> first = els;
            UEl edit = UiWait.Until<UEl>(delegate { List<UEl> e = first ?? UiAll(root); first = null; UEl x = Find(e, u => u.Type == ControlType.Edit && u.Name == "Search"); if (x != null) els = e; return x; }, out waited);
            string said = UiWait.Said("tdfind: the search box", waited, edit != null); if (said != null) Log(said);
            if (edit == null) { TdWhy = "iRacing's search box didn't appear."; Log("tdfind: no search box - stopped"); return null; }
            if (!ClickEl(edit)) return null;
            Thread.Sleep(200);
            if (!TdFront()) return null;
            SendCombo("ctrl+a", 0); Thread.Sleep(80); SendCombo("backspace", 0); Thread.Sleep(150);
            TypeText(text);
            // never carry on if the box did not take the text (it would be the wrong field)
            string typed = EditText(edit);
            if (typed != null && !Same(typed, text)) { TdWhy = "iRacing's search box didn't take the text."; Log("tdfind: the search box shows '" + typed + "', not '" + text + "' - stopped"); return null; }
            // done when the same rows show twice in a row (the list filters a moment after typing)
            List<string> rows = null, prev = null;
            for (int i = 0; i < 14; i++)
            {
                Thread.Sleep(i == 0 ? 900 : 450);
                els = UiAll(root);
                rows = TdRows(root, els, edit);
                if (prev != null && string.Join("|", rows.ToArray()) == string.Join("|", prev.ToArray())) break;
                prev = rows;
            }
            if (rows.Count > max) rows = rows.GetRange(0, max);
            return rows;
        }

        // The text in an Edit control (null when it cannot be read).
        static string EditText(UEl edit)
        {
            try
            {
                object p;
                if (edit.E.TryGetCurrentPattern(ValuePattern.Pattern, out p)) return ((ValuePattern)p).Current.Value;
            }
            catch { }
            return null;
        }

        // The layouts iRacing offers for `track`: search it, press its Select cell (opens the layout list) and read the
        // list without choosing. The list is left open; the next step starts by clicking the search box, which closes it.
        // Returns null (TdWhy says why); an empty list means the track has only one layout.
        static List<string> TdLayouts(string track, int max)
        {
            TdWhy = "";
            if (SessionActive()) { TdWhy = "A session is running. Get out of it first."; Log("tdfind: a session is running - stopped"); return null; }
            AutomationElement root = FindUiWindow();
            if (root == null) { TdWhy = "The iRacing screen isn't open (press HOME)."; Log("tdfind: iRacing UI is not running"); return null; }
            if (!TdAppLive(root, "tdfind")) return null;   // W9-A: before the first press
            List<UEl> els = TdOpenDialog(root, "tdfind"); if (els == null) return null;
            if (EnsurePanel(root, false) == null) return null;
            UEl tsel = PickRow(root, track, track + " button", 20, rs => BestTrackRow(rs, u => u.Name, track));
            if (tsel == null) return null;
            List<UEl> items = TdLayoutMenu(root, tsel, 12);
            var names = new List<string>();
            foreach (UEl u in items) if (!names.Contains(u.Name)) names.Add(u.Name);
            TdRememberLayouts(track, names);
            if (names.Count > max) names = names.GetRange(0, max);
            return names;
        }

        // The layout list that drops down under a track's Select cell, right-aligned with it: links in one tight column
        // starting just under the cell. (The dialog's own Test Drive / Close links are also right-aligned, further down.)
        static List<UEl> TdMenuItems(List<UEl> els, UEl tsel)
        {
            // 2026-11-14 13:12 (seen live, tests/shots/rework/testdrive-uilist-2.txt): iRacing now offers the layouts as MenuItems (Full Course / Club / Short), not Hyperlinks: START found "nothing (only one layout)" since 1 Nov
            var all = els.FindAll(u => (u.Type == ControlType.Hyperlink || u.Type == ControlType.MenuItem) && u.Name.Length > 0 && u.R.Height > 20 && u.R.Height < 45 && u.R.Y > tsel.R.Y && Math.Abs(u.R.Right - tsel.R.Right) < 80
                                       && u.Name != "Test Drive" && u.Name != "Close" && u.Name != "Back" && u.Name != "Last settings");
            all.Sort((x, y) => x.R.Y.CompareTo(y.R.Y));
            var items = new List<UEl>();
            foreach (UEl u in all)
            {
                if (items.Count == 0 ? u.R.Y - tsel.R.Bottom > 40 : u.R.Y - items[items.Count - 1].R.Y > items[items.Count - 1].R.Height * 1.8) break;
                items.Add(u);
            }
            return items;
        }

        // Waits for that list; empty when it never appears.
        static List<UEl> TdLayoutMenu(AutomationElement root, UEl tsel, int tries)
        {
            var items = new List<UEl>();
            for (int i = 0; i < tries && items.Count == 0; i++)
            {
                Thread.Sleep(300);
                items = TdMenuItems(UiAll(root), tsel);
            }
            return items;
        }

        // W9-A: tdfind / tdsetup wait up to 10 s for a live tree before their first press; still stale = TdWhy "The iRacing app is paused."
        static bool TdAppLive(AutomationElement root, string tag)
        {
            string why;
            if (UiAwaitLive(root, tag, out why)) return true;
            TdWhy = UiPausedWhy; Log(tag + ": " + why + " - stopped, nothing pressed");
            return false;
        }

        // tdfind car|track "<text>" | tdfind layout "<track>": list what iRacing shows (to get names exactly right)
        static int CmdTdFind(string[] a)
        {
            if (a.Length < 2 || (a[0] != "car" && a[0] != "track" && a[0] != "layout")) { Log("tdfind: car|track \"text\"  or  layout \"track\""); return 1; }
            List<string> rows = a[0] == "layout" ? TdLayouts(a[1], 12) : TdLookup(a[0], a[1], 12);
            if (rows == null) { Log("tdfind: " + TdWhy); return 1; }
            foreach (string n in rows) Log("tdfind " + a[0] + ": " + n);
            if (rows.Count == 0) Log("tdfind " + a[0] + ": nothing" + (a[0] == "layout" ? " (only one layout)" : " found"));
            return 0;
        }

        static int CmdTdSetup(string[] a)
        {
            var words = new List<string>(); bool noDamage = false, damageOn = false, launch = false;
            foreach (string t in a) { if (t == "--damage-off") noDamage = true; else if (t == "--damage-on") damageOn = true; else if (t == "--launch") launch = true; else words.Add(t); }
            TdWhy = "";
            if (words.Count < 2) { Log("tdsetup: need \"car\" \"track\" [\"layout\"]"); return 1; }
            string car = words[0], track = words[1], layout = words.Count > 2 ? words[2] : "";
            TdPickedLayout = "";
            if (SessionActive()) { TdWhy = "A session is already running."; Log("tdsetup: a session is running - leave it first"); return 3; }
            AutomationElement root = FindUiWindow();
            if (root == null) { TdWhy = "The iRacing screen isn't open (press HOME)."; Log("tdsetup: iRacing UI is not running (press HOME)"); return 2; }
            if (!TdAppLive(root, "tdsetup")) return 3;   // W9-A: before the first press (and before the focus change)
            IntPtr uh = new IntPtr(root.Current.NativeWindowHandle);
            tdUi = uh;
            if (Native.IsIconic(uh)) Native.ShowWindow(uh, 9);
            FocusWindow(uh);
            if (!ClearBlockingPopup(root)) return 1;

            // 1. the Test Drive dialog (the sidebar button toggles it, so only press it when the dialog is closed)
            List<UEl> els = UiAll(root);
            Predicate<UEl> isLast = u => u.Type == ControlType.Hyperlink && u.Name == "Last settings";
            if (Find(els, isLast) == null)
            {
                CmdNav(new string[] { "--button", "Test Drive" });
                for (int i = 0; i < 20 && Find(els, isLast) == null; i++) { Thread.Sleep(400); els = UiAll(root); }
            }
            Cards cards = ReadCards(els);
            // 2026-11-13 16:48: a fresh UI opened the dialog in 0.7 s and its "Last settings" link showed before the car and track cards did;
            // one read found no cards and START stopped. The same retry the 1 Nov fix gave the panel read: look a few more times.
            for (int i = 0; i < 8 && (cards == null || cards.CarName == null || cards.TrackName == null); i++) { Thread.Sleep(300); els = UiAll(root); if (Find(els, isLast) == null) break; cards = ReadCards(els); }
            Log("tdsetup: dialog " + (Find(els, isLast) != null ? "open" : "NOT open") + ", " + els.Count + " elements, cards " +
                (cards == null ? "not found" : (cards.CarName != null ? cards.CarName.Name : "?") + " / " + (cards.TrackName != null ? cards.TrackName.Name : "?")));
            if (cards == null || cards.CarName == null || cards.TrackName == null) { TdWhy = "The Test Drive window isn't open in iRacing."; return 1; }

            // 2. car
            string carShown = car;   // iRacing's own name for it once picked (the final check compares against this, not the session info's name)
            if (!CardIsCar(cards.CarName.Name, car))
            {
                if (EnsurePanel(root, true) == null) return 1;
                if (PickRow(root, car, car, 12) == null)
                {
                    string last = LastWord(car);
                    if (last.Length == 0 || PickRow(root, last, car, 8, rs => SameMakeAndEnd(rs, u => u.Name, car)) == null) return 1;
                }
                string want = PickedName.Length > 0 ? PickedName : car;
                LearnAlias(car, PickedName);   // iRacing's own name for it, as clicked
                carShown = want;
                bool changed = false;
                for (int i = 0; i < 10 && !changed; i++) { Thread.Sleep(400); els = UiAll(root); cards = ReadCards(els); changed = cards != null && cards.CarName != null && (Same(cards.CarName.Name, want) || CardIsCar(cards.CarName.Name, car)); }
                if (!changed) { TdWhy = "iRacing didn't switch to " + car + "."; Log("tdsetup: the car did not change to " + car); return 1; }
            }
            // 3. damage off / on (the switch lives in the Set Car panel; green = damage is disabled)
            if (noDamage || damageOn)
            {
                string whyBefore = TdWhy;
                els = EnsurePanel(root, true);
                if (els == null)
                {
                    // 22 Oct: "the Set Car panel did not open - stopped" although the card already showed the right car. The damage switch is a
                    // nicety; if the Test Drive window itself is still there, go on with iRacing's current damage setting. If the window is gone, stop.
                    els = UiAll(root);
                    if (!DialogOpen(els) || ReadCards(els) == null) return 1;
                    TdWhy = whyBefore;
                    Log("tdsetup: damage switch not reachable - starting with iRacing's current damage setting");
                    TdDamageUnread(noDamage);
                }
                else
                {
                    // W8-D item 3: "switch not found" on every real start since 11-15 (6 of 6): the toggle-switch id is looked for first (the
                    // October UI), then the switch beside the label that names damage; when neither is there the candidates go to the log once
                    List<TdRow> rows = TdRowsOf(els); string how;
                    int at = TdDamageIndex(rows, out how);
                    UEl sw = at >= 0 ? els[at] : null;
                    if (sw == null) Log("tdsetup: damage switch candidates: " + TdDamageCandidates(rows));
                    else if (how != "id") Log("tdsetup: damage switch found by its " + how);
                    bool? on = sw == null ? (bool?)null : DamageSwitchRead(sw);
                    bool wantDisabled = noDamage;
                    if (on != null && on != wantDisabled)
                    {
                        if (UiPressRefused(sw.E)) return 1;   // W9-A: never into a paused app (TdWhy says so)
                        try { ((InvokePattern)sw.E.GetCurrentPattern(InvokePattern.Pattern)).Invoke(); }
                        catch { try { ((TogglePattern)sw.E.GetCurrentPattern(TogglePattern.Pattern)).Toggle(); } catch { ClickEl(sw); } }
                        Thread.Sleep(500);
                        on = DamageSwitchRead(sw);
                    }
                    Log("tdsetup: car damage " + (sw == null ? "switch not found" : on == null ? "switch not read" : on == wantDisabled ? (wantDisabled ? "disabled" : "enabled") : "could NOT be set"));
                    // what Paddock saw, never what it hoped: damage= (his choice) stays; damageSeen says whether iRacing's switch was set to it
                    if (on != null && on == wantDisabled) TdDamageSeen(wantDisabled, wantDisabled ? "off" : "on");
                    else TdDamageUnread(wantDisabled);
                }
            }
            // 4. track and layout
            els = UiAll(root); cards = ReadCards(els);
            string layoutMenu = layout != "" ? LayoutAlias(words[1], layout) : "";   // iRacing's menu name, when a START taught it
            bool trackOk = cards != null && Same(cards.TrackName.Name, track) && (layout == "" || (cards.Layout != null && (Same(cards.Layout.Name, layoutMenu) || LayoutKey(cards.Layout.Name) == LayoutKey(layout))));
            if (trackOk && cards.Layout != null) TdPickedLayout = cards.Layout.Name;
            string trackShown = track;   // iRacing's own name for the track once picked
            if (!trackOk && cards != null)
            {
                if (EnsurePanel(root, false) == null) return 1;
                string trackAsked = track;
                UEl tsel = PickRow(root, track, track + " button", 8, rs => BestTrackRow(rs, u => u.Name, trackAsked));
                if (tsel != null) trackShown = TrackKeyName(PickedName, track);
                if (tsel == null)
                {
                    // iRacing's session info can carry the layout in the track's name ("Tsukuba Circuit 2k Full"): try the
                    // name without its last words, and take those words as the layout ("2k Full" = "2000 Full")
                    string[] w = track.Split(' ');
                    for (int cut = 1; cut < w.Length && tsel == null; cut++)
                    {
                        string shorter = string.Join(" ", w, 0, w.Length - cut);
                        string shortAsked = shorter;
                        tsel = PickRow(root, shorter, shorter + " button", 5, rs => BestTrackRow(rs, u => u.Name, shortAsked));
                        if (tsel != null)
                        {
                            trackShown = TrackKeyName(PickedName, shorter);
                            string rest = Regex.Replace(string.Join(" ", w, w.Length - cut, cut), @"(\d+)k\b", "${1}000", RegexOptions.IgnoreCase);
                            Log("tdsetup: '" + track + "' is track '" + shorter + "' with layout '" + rest + "'");
                            track = shorter; if (layout == "") layout = rest;
                        }
                    }
                    if (tsel == null) { TdWhy = "iRacing has no track called " + words[1] + " on the list."; return 1; }
                }
                // the Select cell opens the list of layouts; pick the named one (exact, then close enough), or the first
                UEl item = null; var offered = new List<string>();
                for (int i = 0; i < 15 && item == null; i++)
                {
                    Thread.Sleep(300);
                    els = UiAll(root);
                    // the layout list drops down under that Select cell, right-aligned with it
                    var items = TdMenuItems(els, tsel);
                    offered = items.ConvertAll(u => u.Name);
                    item = layout != "" ? BestLayout(items, u => u.Name, LayoutAlias(words[1], layout)) : null;
                    if (item == null && layout != "") item = BestLayout(items, u => u.Name, layout);
                    if (item == null && layout == "" && items.Count > 0) item = items[0];
                }
                TdRememberLayouts(words[1], offered);
                if (item == null)
                {
                    // a track with a single layout may have been chosen by the Select press itself
                    els = UiAll(root); cards = ReadCards(els);
                    // (no layout list at all = the track has just one layout, so the one asked for is the one it has)
                    if (cards == null || !(Same(cards.TrackName.Name, trackShown) || Same(cards.TrackName.Name, track)) || (layout != "" && offered.Count > 0))
                    {
                        TdWhy = layout != "" ? "iRacing names the " + track + " layouts differently. Pick one on the LAYOUTS page." : "iRacing didn't show the layouts for " + track + ".";
                        Log("tdsetup: layout '" + layout + "' not offered for " + track + (offered.Count > 0 ? " (offered: " + string.Join(", ", offered.ToArray()) + ")" : ""));
                        return 1;
                    }
                }
                else
                {
                    if (layout != "" && !Same(item.Name, layout)) Log("tdsetup: layout '" + layout + "' taken as '" + item.Name + "'");
                    TdPickedLayout = item.Name;
                    if (UiPressRefused(item.E)) return 1;   // W9-A: never into a paused app (TdWhy says so)
                    try { ((InvokePattern)item.E.GetCurrentPattern(InvokePattern.Pattern)).Invoke(); } catch { ClickEl(item); }
                    Thread.Sleep(900);
                }
            }
            // 5. check
            els = UiAll(root); cards = ReadCards(els);
            if (cards == null || !(Same(cards.CarName.Name, carShown) || CardIsCar(cards.CarName.Name, car)) || !(Same(cards.TrackName.Name, trackShown) || Same(cards.TrackName.Name, track)))
            { TdWhy = "iRacing shows " + (cards == null ? "nothing" : cards.CarName.Name + " at " + cards.TrackName.Name) + " instead of what was asked."; Log("tdsetup: the cards show " + (cards == null ? "nothing" : cards.CarName.Name + " / " + cards.TrackName.Name) + " - not what was asked"); return 1; }
            Log("tdsetup: " + cards.CarName.Name + " at " + cards.TrackName.Name + (cards.Layout != null ? " (" + cards.Layout.Name + ")" : ""));
            if (!launch) return 0;
            int lrc = CmdTestDrive(new string[0]);
            if (lrc != 0) TdWhy = "iRacing's Test Drive button didn't start the session.";
            return lrc;
        }
    }
}
