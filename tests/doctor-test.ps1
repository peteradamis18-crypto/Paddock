# Rig Doctor (dash\src\doctor.cs).
# 0. offline (W31-B, runs from a worktree too): a throw-away exe built from dash\src + the harness below, with the Doctor's seams
#    swapped (session, uptime, idle time, the check it starts, the voice key and mics, ffmpeg, free space, the folders, the add-on
#    folders) and every fix stubbed, so nothing starts, stops or asks a real app, mic or disk; probe files only in %TEMP%.
#    a. fixable per item in the JSON (only the 7 with a fix)   b. FIX press: FIXING, or NOT FIXED with each reason in the log
#    c. the idle rule: an app fix waits while Peter is at the PC (WAITING, middle dot, PC IN USE), not in the first 10 min, not after his press
#    d. VOICE: KEY NEEDED / NO MIC / ok   e. recorder, vault disk, folders writable, add-on READY   f. the labels (timings, frame rate, asks)
# 1-2. live (C-04): a stray launcher error box is closed. A real #32770 (the same class as the Explorer box that sat behind the sim)
# is owned by a stand-in process, not by explorer. dash\stray-owner.txt tells the doctor to treat that process as the launcher for this
# run. One doctor check must close the matching box, leave the others, and not move the focus. From a worktree: NOT RUN (main's irdash).
#   powershell -ExecutionPolicy Bypass -File tests\doctor-test.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree -Offline
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }

$shots = Join-Path $root 'tests\shots'
New-Item -ItemType Directory -Force $shots | Out-Null
$api = 'http://localhost:8199'
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
function Section($title) { Assert-RigFree -Where $title; Write-Output $title }
function J($path) { $r = Invoke-WebRequest -UseBasicParsing "$api$path" -TimeoutSec 8; [Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json }

# ---------------- 0. offline: the Doctor's rules in a throw-away exe (W31-B) ----------------
$harness = @'
// tests\doctor-test.ps1 section 0 only: compiled with dash\src\*.cs into a throw-away exe in %TEMP%. Every seam is swapped and every
// fix stubbed (it only records the id), so nothing here starts, stops or asks a real app, mic, disk or the real add-on folders.
using System;
using System.Collections.Generic;
using System.IO;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class DoctorMain
    {
        static int pass, fail;
        static void Ok(string what, bool c, string why) { if (c) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what + (string.IsNullOrEmpty(why) ? "" : "  [" + why + "]")); } }
        const string D = "\u00B7";
        static string logFile;
        static string LogText() { Log.Flush(3000); try { return File.Exists(logFile) ? File.ReadAllText(logFile) : ""; } catch { return ""; } }
        static int Count(string hay, string needle) { int n = 0, i = 0; while ((i = hay.IndexOf(needle, i, StringComparison.Ordinal)) >= 0) { n++; i += needle.Length; } return n; }
        static Dictionary<string, object> P(string j) { return (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(j); }
        static string S(Dictionary<string, object> d, string k) { object v; return d.TryGetValue(k, out v) ? Convert.ToString(v) : null; }
        static string J(string[] r) { return r == null ? "null" : string.Join(" | ", r); }

        static int Main(string[] args)
        {
            Console.OutputEncoding = new System.Text.UTF8Encoding(false);
            string tmp = args[0]; logFile = Path.Combine(tmp, "doctor.log"); Log.FilePath = logFile;
            bool session = false; double up = 3600, idle = 600; int checks = 0; List<string> did = new List<string>();
            Doctor.Init(tmp, tmp);
            Doctor.SessionNow = delegate { return session; };
            Doctor.Uptime = delegate { return up; };
            Doctor.IdleSec = delegate { return idle; };
            Doctor.RunCheck = delegate { checks++; };
            Doctor.StubFixesForTest(delegate (string id) { did.Add(id); return "pretend fix"; });
            Doctor.HoldWhy = delegate { return null; };      // W55: no hold unless a section sets one (never the real sim or START mark)

            Console.WriteLine("0a. fixable in the Doctor's JSON: true only for the items with a fix");
            string[] fixable = { "overlays_running", "crewchief", "streamdeck", "onedrive", "simhub", "wheel", "bk", "schedule" };
            string[] notFixable = { "overlays_visible", "simhub_profile", "irdash", "screens", "graphics", "disk", "telemetry", "sim_priority", "timings", "performance", "voice", "recorder", "vault_disk", "folders", "addon" };
            List<string[]> rows = new List<string[]>();
            foreach (string id in fixable) rows.Add(new[] { id, "bad" });
            foreach (string id in notFixable) rows.Add(new[] { id, "warn" });
            string json = Doctor.JsonForTest(rows.ToArray());
            Dictionary<string, Dictionary<string, object>> it = new Dictionary<string, Dictionary<string, object>>();
            foreach (object o in (object[])P(json)["items"]) { Dictionary<string, object> x = (Dictionary<string, object>)o; it[S(x, "id")] = x; }
            bool allYes = true, allNo = true, allSay = true;
            foreach (string id in fixable) allYes &= it.ContainsKey(id) && it[id]["fixable"] is bool && (bool)it[id]["fixable"];
            foreach (string id in notFixable) allNo &= it.ContainsKey(id) && it[id]["fixable"] is bool && !(bool)it[id]["fixable"];
            foreach (Dictionary<string, object> x in it.Values) allSay &= x.ContainsKey("say");
            Ok("the 8 with a fix say fixable:true (overlays_running, crewchief, streamdeck, onedrive, simhub, wheel, bk, schedule)", allYes, json);
            Ok("the 15 others say fixable:false (screens, graphics, disk, voice, recorder, vault_disk, folders, addon ...)", allNo, json);
            Ok("every item carries a say field (valid JSON, " + it.Count + " items)", allSay && it.Count == 23, "");

            Console.WriteLine("0b. a FIX press answers FIXING or NOT FIXED, with the reason in the log");
            int code; Dictionary<string, object> a;
            Func<string, string, string, bool> notFixed = delegate (string id, string why, string words)
            {
                int c0 = LogText().Length;
                a = P(Doctor.Press(id, out code));
                string added = LogText().Substring(c0);
                return code == 200 && S(a, "say") == "NOT FIXED" && S(a, "ok") == "False" && S(a, "why") == why && added.Contains("doctor: fix " + id + " not fixed: " + words);
            };
            int ch0 = checks;
            Ok("screens (no fix): NOT FIXED, log \"no fix for it\", and the check runs again", notFixed("screens", "nofix", "no fix for it") && checks == ch0 + 1, LogText());
            Ok("voice (warn only): NOT FIXED, no fix for it", notFixed("voice", "nofix", "no fix for it"), "");
            Ok("addon (the update is the lead's): NOT FIXED, no fix for it", notFixed("addon", "nofix", "no fix for it"), "");
            session = true; ch0 = checks;
            Ok("a session on: NOT FIXED, \"a session is on\", nothing runs", notFixed("crewchief", "session", "a session is on") && checks == ch0, "");
            session = false; up = 100;
            Ok("uptime 100 s: NOT FIXED, \"the PC started under 150 s ago\"", notFixed("crewchief", "uptime", "the PC started under 150 s ago"), "");
            up = 3600;
            Doctor.TriesForTest("crewchief", 3, 600);
            Ok("3 tries in the last 120 min: NOT FIXED, \"3 tries used\"", notFixed("crewchief", "spent", "3 tries used, the next after 120 min"), "");
            Doctor.TriesForTest("crewchief", 1, 30);
            Ok("tried 30 s ago: NOT FIXED, \"tried under 60 s ago\"", notFixed("crewchief", "soon", "tried under 60 s ago"), "");
            Doctor.TriesForTest("streamdeck", 1, 600);
            Ok("Stream Deck tried 10 min ago: NOT FIXED, \"tried within the hour\"", notFixed("streamdeck", "hourly", "tried within the hour (Stream Deck)"), "");
            Doctor.TriesForTest("crewchief", 1, 61);
            Ok("tried 61 s ago: no longer throttled (FIXING)", S(P(Doctor.Press("crewchief", out code)), "say") == "FIXING", "");
            Doctor.TriesForTest("crewchief", 0, 0); idle = 5; ch0 = checks;
            a = P(Doctor.Press("crewchief", out code));
            Ok("Peter at the PC (5 s idle) presses FIX: FIXING (his press is his yes), the check runs, logged", code == 200 && S(a, "say") == "FIXING" && S(a, "ok") == "True" && checks == ch0 + 1 && LogText().Contains("doctor: fix crewchief pressed"), J(new[] { S(a, "say"), S(a, "why") }));
            Ok("a repeat of the press gets the same JSON again (LastPress)", Doctor.LastPress() == "{\"ok\":true,\"say\":\"FIXING\",\"why\":\"\"}", Doctor.LastPress());
            a = P(Doctor.Press("x\" y", out code));
            Ok("a bad id: 400, NOT FIXED", code == 400 && S(a, "say") == "NOT FIXED", "");
            ch0 = checks; a = P(Doctor.Press("", out code));
            Ok("no id: CHECKING (the whole check)", code == 200 && S(a, "say") == "CHECKING" && checks == ch0 + 1, "");

            Console.WriteLine("0c. an app fix waits while Peter is at the PC (2 min without input), except in the first 10 minutes after logon");
            foreach (string id in fixable) Doctor.TriesForTest(id, 0, 0);
            idle = 30; up = 3600; did.Clear();
            string[] r = Doctor.ApplyForTest("crewchief", "warn");
            Ok("idle 30 s: the CrewChief fix waits, say WAITING " + D + " PC IN USE, no try made", r[6] == "WAITING " + D + " PC IN USE" && !did.Contains("crewchief"), J(r));
            Doctor.ApplyForTest("crewchief", "warn");
            Ok("the log says once: doctor: fix crewchief waits, Peter is at the PC", Count(LogText(), "doctor: fix crewchief waits, Peter is at the PC") == 1, "");
            bool waits = true; foreach (string id in new[] { "simhub", "wheel", "bk", "streamdeck", "overlays_running" }) { r = Doctor.ApplyForTest(id, "bad"); waits &= r[6] == Doctor.Waiting; }
            Ok("simhub, wheel, bk, streamdeck, overlays_running wait the same way, none started", waits && did.Count == 0, string.Join(",", did.ToArray()));
            r = Doctor.ApplyForTest("onedrive", "warn");
            Ok("OneDrive (not an app start) is fixed while he is here", did.Contains("onedrive") && r[6] == "", J(r));
            idle = 121; did.Clear();
            r = Doctor.ApplyForTest("crewchief", "warn");
            Ok("idle 121 s: the CrewChief fix runs, say empty", did.Contains("crewchief") && r[6] == "", J(r));
            foreach (string id in fixable) Doctor.TriesForTest(id, 0, 0);
            idle = 5; up = 300; did.Clear();
            r = Doctor.ApplyForTest("wheel", "bad");
            Ok("5 min after logon, idle 5 s: the wheel app is started (the apps are meant to come up)", did.Contains("wheel") && r[6] == "", J(r));
            up = 599; r = Doctor.ApplyForTest("bk", "bad");
            Ok("599 s after logon: still started", did.Contains("bk"), "");
            up = 600; r = Doctor.ApplyForTest("simhub", "bad");
            Ok("600 s after logon, idle 5 s: waits", !did.Contains("simhub") && r[6] == Doctor.Waiting, J(r));
            Doctor.TriesForTest("simhub", 0, 0); up = 3600; Doctor.Press("simhub", out code); r = Doctor.ApplyForTest("simhub", "bad");
            Ok("after his FIX press on it: started though he is here", did.Contains("simhub") && r[6] == "", J(r));
            Doctor.TriesForTest("crewchief", 0, 0); idle = 600; session = true; did.Clear(); r = Doctor.ApplyForTest("crewchief", "bad");
            Ok("a session on: nothing started", did.Count == 0, "");
            session = false; Doctor.TriesForTest("crewchief", 3, 600); r = Doctor.ApplyForTest("crewchief", "bad");
            Ok("tries used up: the ask is the label SPOTTER WON'T START", r[5] == "SPOTTER WON'T START" && did.Count == 0, J(r));

            Console.WriteLine("0c2. W55: the automatic fixes hold while the sim loads, after a START press and around his official race; his FIX press still works");
            string holdWhy = "official race in 12 min";
            Doctor.HoldWhy = delegate { return holdWhy; };
            foreach (string id in fixable) Doctor.TriesForTest(id, 0, 0);
            idle = 600; up = 3600; session = false; did.Clear();
            int lg0 = LogText().Length;
            bool allHeld = true; foreach (string id in new[] { "crewchief", "simhub", "wheel", "bk", "streamdeck", "overlays_running", "onedrive" }) { r = Doctor.ApplyForTest(id, "bad"); allHeld &= r[6] == ""; }
            string heldLog = LogText().Substring(lg0);
            Ok("official race in 12 min, Peter away: no fix runs (CrewChief, SimHub, wheel, ButtKicker, Stream Deck, overlays, OneDrive), no try used", allHeld && did.Count == 0, string.Join(",", did.ToArray()));
            Ok("one log line a minute at most: \"doctor: automatic fixes held, official race in 12 min (...)\"", Count(heldLog, "doctor: automatic fixes held, official race in 12 min (") == 1, heldLog);
            Doctor.TriesForTest("crewchief", 0, 0); ch0 = checks;
            a = P(Doctor.Press("crewchief", out code));
            r = Doctor.ApplyForTest("crewchief", "bad");
            Ok("his FIX press in the hold: FIXING, and the fix runs", S(a, "say") == "FIXING" && checks == ch0 + 1 && did.Contains("crewchief"), J(r));
            holdWhy = "the sim is loading"; did.Clear(); Doctor.TriesForTest("simhub", 0, 0);
            r = Doctor.ApplyForTest("simhub", "bad");
            Ok("the sim loading holds it too", did.Count == 0, "");
            holdWhy = null; r = Doctor.ApplyForTest("simhub", "bad");
            Ok("no hold: the fix runs again", did.Contains("simhub"), J(r));
            Doctor.HoldWhy = delegate { return null; };

            Console.WriteLine("0d. VOICE: KEY NEEDED, NO MIC, ok; never a fix");
            string prov = "none"; int mics = 2;
            Doctor.VoiceProvider = delegate { return prov; }; Doctor.MicCount = delegate { return mics; };
            r = Doctor.CheckForTest("voice"); Ok("no key: warn KEY NEEDED", r[2] == "warn" && r[3] == "KEY NEEDED", J(r));
            prov = "openai"; mics = 0; r = Doctor.CheckForTest("voice"); Ok("a key, no mic: warn NO MIC", r[2] == "warn" && r[3] == "NO MIC", J(r));
            mics = 2; r = Doctor.CheckForTest("voice"); Ok("a key and 2 mics: ok OPENAI " + D + " 2 MICS", r[2] == "ok" && r[3] == "OPENAI " + D + " 2 MICS" && r[4] == "", J(r));
            prov = "off"; mics = 0; r = Doctor.CheckForTest("voice"); Ok("voice off: ok VOICE OFF", r[2] == "ok" && r[3] == "VOICE OFF", J(r));

            Console.WriteLine("0e. the new checks with pretend paths and free space");
            string ff = Path.Combine(tmp, @"bin\ffmpeg.exe"); Doctor.FfmpegFile = delegate { return ff; };
            r = Doctor.CheckForTest("recorder"); Ok("no ffmpeg: warn NO RECORDER", r[2] == "warn" && r[3] == "NO RECORDER", J(r));
            Directory.CreateDirectory(Path.GetDirectoryName(ff)); File.WriteAllText(ff, "x");
            r = Doctor.CheckForTest("recorder"); Ok("ffmpeg there: ok RECORDER READY", r[2] == "ok" && r[3] == "RECORDER READY", J(r));
            double gb = 12; string asked = null; string vault = Path.Combine(tmp, "vault");
            Doctor.VaultDir = delegate { return vault; }; Doctor.FreeGb = delegate (string p) { asked = p; return gb; };
            r = Doctor.CheckForTest("vault_disk"); Ok("vault drive 12 GB free: bad VAULT DISK 12 GB, ask VAULT DISK 12 GB LEFT (it measured the vault's path)", r[2] == "bad" && r[3] == "VAULT DISK 12 GB" && r[5] == "VAULT DISK 12 GB LEFT" && asked == vault, J(r));
            gb = 30.7; r = Doctor.CheckForTest("vault_disk"); Ok("30.7 GB: warn VAULT DISK 30 GB, no ask", r[2] == "warn" && r[3] == "VAULT DISK 30 GB" && r[5] == "", J(r));
            gb = 45; r = Doctor.CheckForTest("vault_disk"); Ok("45 GB: warn VAULT DISK 45 GB (under the recorder's 50 GB)", r[2] == "warn" && r[3] == "VAULT DISK 45 GB", J(r));
            gb = 50; r = Doctor.CheckForTest("vault_disk"); Ok("50 GB: ok", r[2] == "ok" && r[3] == "VAULT DISK 50 GB", J(r));
            Ok("vault rule is the recorder's figure (VaultState: 14.9 bad, 15 warn, 49.9 warn, 50 ok)", Doctor.VaultState(14.9) == "bad" && Doctor.VaultState(15) == "warn" && Doctor.VaultState(49.9) == "warn" && Doctor.VaultState(50) == "ok", "");
            gb = -1; r = Doctor.CheckForTest("vault_disk"); Ok("no such drive: warn VAULT DRIVE MISSING", r[2] == "warn" && r[3] == "VAULT DRIVE MISSING", J(r));
            Ok("W35-A: the iRacing drive warns at 40 GB (DiskState: 14.9 bad, 15 warn, 39 warn, 40 ok, 45 ok; VaultState 45 warn)", Doctor.DiskState(14.9) == "bad" && Doctor.DiskState(15) == "warn" && Doctor.DiskState(39) == "warn" && Doctor.DiskState(40) == "ok" && Doctor.DiskState(45) == "ok" && Doctor.VaultState(45) == "warn", "");
            string tel = Path.Combine(tmp, "telemetry"), field = Path.Combine(vault, "field"); Directory.CreateDirectory(tel);
            string[] dirs = { tel, field }; Doctor.WritableDirs = delegate { return dirs; };
            r = Doctor.CheckForTest("folders");
            Ok("both folders writable (the field log folder is made, as field.cs would): ok FOLDERS WRITABLE", r[2] == "ok" && r[3] == "FOLDERS WRITABLE" && Directory.Exists(field), J(r));
            Ok("no probe file is left behind", Directory.GetFiles(tel).Length == 0 && Directory.GetFiles(field).Length == 0, "");
            string nope = Path.Combine(tmp, "no-telemetry"); dirs = new[] { nope, field };
            r = Doctor.CheckForTest("folders");
            Ok("the .ibt folder missing: warn FOLDER NOT WRITABLE " + D + " TELEMETRY, and it is not made (iRacing's folder)", r[2] == "warn" && r[3] == "FOLDER NOT WRITABLE " + D + " TELEMETRY" && !Directory.Exists(nope), J(r));
            string afile = Path.Combine(tmp, "a-file"); File.WriteAllText(afile, "x"); dirs = new[] { tel, Path.Combine(afile, "field") };
            r = Doctor.CheckForTest("folders");
            Ok("the field log folder cannot be written: warn FOLDER NOT WRITABLE " + D + " FIELD LOG", r[2] == "warn" && r[3] == "FOLDER NOT WRITABLE " + D + " FIELD LOG", J(r));
            // W33-A: iRacing's telemetry folder is never written: a watcher sees zero new files; read-only reads NOT WRITABLE; unset reads NOT SET
            string ptel = Path.Combine(tmp, "iracing-telemetry"); Directory.CreateDirectory(ptel); File.WriteAllText(Path.Combine(ptel, "old.ibt"), "x");
            dirs = new[] { ptel, field };
            FileSystemWatcher fsw = new FileSystemWatcher(ptel); int seen = 0; fsw.Created += delegate { seen++; }; fsw.Renamed += delegate { seen++; }; fsw.EnableRaisingEvents = true;
            for (int n = 0; n < 5; n++) r = Doctor.CheckForTest("folders");
            System.Threading.Thread.Sleep(300);
            Ok("a normal telemetry folder reads ok, and five checks made zero new files there", r[2] == "ok" && seen == 0 && Directory.GetFiles(ptel).Length == 1, J(r) + " seen=" + seen);
            File.SetAttributes(ptel, FileAttributes.ReadOnly | FileAttributes.Directory);
            r = Doctor.CheckForTest("folders");
            Ok("W35-A: a telemetry folder with the R attribute reads ok, no file made", r[2] == "ok" && seen == 0, J(r));
            File.SetAttributes(ptel, FileAttributes.Directory); fsw.Dispose();
            Ok("the R attribute is cleared afterwards", (new DirectoryInfo(ptel).Attributes & FileAttributes.ReadOnly) == 0, "");
            Doctor.AclRead = delegate (DirectoryInfo d) { throw new InvalidOperationException("no acl"); };
            r = Doctor.CheckForTest("folders");
            Ok("W35-A: an ACL read that throws reads ok (unknown, not NOT WRITABLE)", r[2] == "ok", J(r));
            Doctor.AclRead = delegate (DirectoryInfo d) { return d.GetAccessControl(); };
            dirs = new string[] { null, field }; r = Doctor.CheckForTest("folders");
            Ok("telemetry dir null: warn TELEMETRY FOLDER NOT SET (not NOT WRITABLE)", r[2] == "warn" && r[3] == "TELEMETRY FOLDER NOT SET", J(r));
            dirs = new[] { "", field }; r = Doctor.CheckForTest("folders");
            Ok("telemetry dir empty: warn TELEMETRY FOLDER NOT SET", r[3] == "TELEMETRY FOLDER NOT SET", J(r));
            // a press while a check runs gets a second look; asked is cleared when the item turns ok
            Doctor.TriesForTest("crewchief", 0, 0); idle = 5; session = false; Doctor.RunningForTest(false); Doctor.Press("crewchief", out code);
            Ok("a press with no check running sets no rerun", !Doctor.TakeRerunForTest(), "");
            Doctor.RunningForTest(true); string pj = Doctor.Press("crewchief", out code);
            Ok("a press during a running check sets the rerun flag (taken once, then clear)", Doctor.TakeRerunForTest() && !Doctor.TakeRerunForTest(), pj);
            Doctor.RunningForTest(false);
            Doctor.TriesForTest("crewchief", 0, 0); idle = 5; up = 3600; Doctor.Press("crewchief", out code);
            did.Clear(); Doctor.ApplyForTest("crewchief", "ok"); idle = 5;
            r = Doctor.ApplyForTest("crewchief", "bad");
            Ok("asked is cleared when the item turns ok: a later death meets the idle rule again (WAITING)", r[6] == Doctor.Waiting && !did.Contains("crewchief"), J(r));
            string inst = Path.Combine(tmp, "installed"), staged = Path.Combine(tmp, "staged");
            Action<string, string> man = delegate (string dir, string v) { Directory.CreateDirectory(dir); File.WriteAllText(Path.Combine(dir, "manifest.json"), "{ \"Name\": \"Rig Intro\", \"Version\":  \"" + v + "\" }"); };
            Doctor.AddonInstalledDir = delegate { return inst; }; Doctor.AddonStagedDir = delegate { return staged; };
            man(inst, "1.17.5"); man(staged, "1.17.6");
            r = Doctor.CheckForTest("addon"); Ok("1.17.6 staged, 1.17.5 installed: warn ADD-ON 1.17.6 READY", r[2] == "warn" && r[3] == "ADD-ON 1.17.6 READY", J(r));
            man(staged, "1.17.5"); r = Doctor.CheckForTest("addon"); Ok("the same version: ok ADD-ON 1.17.5", r[2] == "ok" && r[3] == "ADD-ON 1.17.5", J(r));
            man(inst, "1.17.10"); man(staged, "1.17.9"); r = Doctor.CheckForTest("addon"); Ok("1.17.10 installed, 1.17.9 staged: ok (numbers, not text)", r[2] == "ok" && r[3] == "ADD-ON 1.17.10", J(r));
            Directory.Delete(inst, true); r = Doctor.CheckForTest("addon"); Ok("none installed: warn ADD-ON MISSING", r[2] == "warn" && r[3] == "ADD-ON MISSING", J(r));

            Console.WriteLine("0f. the labels");
            PerfRow smooth = new PerfRow(); smooth.V = 2; smooth.Verdict = "";
            Ok("frame rate: SMOOTH " + D + " 3 TO CHECK", Doctor.PerfLabel(false, true, smooth, 3) == "SMOOTH " + D + " 3 TO CHECK", Doctor.PerfLabel(false, true, smooth, 3));
            PerfRow held = new PerfRow(); held.V = 2; held.Verdict = "held";
            Ok("frame rate: HELD LIMIT (nothing to check)", Doctor.PerfLabel(false, true, held, 0) == "HELD LIMIT", "");
            PerfRow frz = new PerfRow(); frz.V = 2; frz.FrzLen = 1.5; frz.FrzLap = 12;
            Ok("frame rate: FREEZE " + D + " LAP 12", Doctor.PerfLabel(false, true, frz, 0) == "FREEZE " + D + " LAP 12", Doctor.PerfLabel(false, true, frz, 0));
            Ok("frame rate: REPORT PENDING / NO REPORT YET", Doctor.PerfLabel(true, true, null, 2) == "REPORT PENDING" && Doctor.PerfLabel(false, true, null, 0) == "NO REPORT YET", "");
            string tsv = Path.Combine(tmp, "timings.tsv");
            File.WriteAllText(tsv, "2026-12-04 20:00:00\tboot_ui\t72.6\t\r\n2026-12-04 20:10:00\tstart_to_session\t51.2\t\r\n2026-12-04 20:10:05\tstart_to_car\t55.0\t\r\n2026-12-04 21:00:00\tsim_exit\t7.6\t\r\n");
            Timings.Init(tsv, Path.Combine(tmp, "start-mark.txt"));
            string tl = Timings.Summary();
            Ok("timings: LOADED 0:51 " + D + " IN CAR 0:55 " + D + " SIM CLOSES 0:08 " + D + " IRACING READY " + D + " 1:13 AFTER LOGON", tl == "LOADED 0:51 " + D + " IN CAR 0:55 " + D + " SIM CLOSES 0:08 " + D + " IRACING READY " + D + " 1:13 AFTER LOGON", tl);
            bool labels = true; string[] gs = Doctor.GiveupsForTest();
            foreach (string g in gs) labels &= System.Text.RegularExpressions.Regex.IsMatch(g, "^[A-Z0-9 '\u00B7]+$") && g.IndexOf("CLAUDE", StringComparison.Ordinal) < 0;
            Ok("every give-up ask is a label, never \"ask Claude\" (" + gs.Length + ": " + string.Join(", ", gs) + ")", labels && gs.Length == 6, "");

            Console.WriteLine("0g. W49 SCHEDULE OLD: the season is over; FIX loads the newest season PDF found here; none there = NOT FIXED " + D + " NO PDF");
            bool over = false; string spdf = "", loadWhy = null; int loads = 0;
            Doctor.ScheduleOver = delegate { return over; }; Doctor.SchedulePdf = delegate { return spdf; };
            Doctor.ScheduleLoad = delegate { loads++; if (loadWhy == null) over = false; return loadWhy; };
            session = false; up = 3600; idle = 600;
            r = Doctor.CheckForTest("schedule"); Ok("the season runs: ok SCHEDULE CURRENT, no fix line", r[2] == "ok" && r[3] == "SCHEDULE CURRENT" && r[4] == "", J(r));
            over = true; r = Doctor.CheckForTest("schedule"); Ok("the season is over, no PDF: warn SCHEDULE OLD", r[2] == "warn" && r[3] == "SCHEDULE OLD", J(r));
            Doctor.TriesForTest("schedule", 0, 0);
            a = P(Doctor.Press("schedule", out code));
            Ok("FIX with no PDF: NOT FIXED " + D + " NO PDF (why nopdf), logged, nothing loaded, never a download", code == 200 && S(a, "say") == "NOT FIXED " + D + " NO PDF" && S(a, "why") == "nopdf" && loads == 0 && LogText().Contains("doctor: fix schedule not fixed: no season PDF in Downloads or data\\official"), J(new[] { S(a, "say"), S(a, "why") }));
            did.Clear(); r = Doctor.ApplyForTest("schedule", "warn");
            Ok("the Doctor's own pass with no PDF tries nothing and uses no try", !did.Contains("schedule"), J(r));
            spdf = "2027 Season 1 Schedule.pdf"; r = Doctor.CheckForTest("schedule");
            Ok("a season PDF found: still SCHEDULE OLD, the fix line names the file", r[2] == "warn" && r[3] == "SCHEDULE OLD" && r[4].Contains(spdf), J(r));
            a = P(Doctor.Press("schedule", out code));
            Ok("FIX with the PDF there: FIXING (the check runs and its fix loads it)", code == 200 && S(a, "say") == "FIXING" && S(a, "ok") == "True", J(new[] { S(a, "say"), S(a, "why") }));
            string sdone = Doctor.FixScheduleForTest();
            Ok("the fix loads it once and the season is current again (the check then reads ok)", sdone != null && sdone.Contains(spdf) && loads == 1 && Doctor.CheckForTest("schedule")[2] == "ok", sdone);
            over = true; loadWhy = "NOT A SEASON PDF"; sdone = Doctor.FixScheduleForTest();
            Ok("a PDF that is not a schedule: not fixed (null), the reason logged", sdone == null && LogText().Contains("doctor: schedule: " + spdf + " not loaded - NOT A SEASON PDF"), sdone);

            Console.WriteLine(pass + " passed, " + fail + " failed");
            return fail;
        }
    }
}
'@
'doctor test'
Assert-RigFree -Offline -Where '0. offline'
'0. offline: the Doctor''s rules in a throw-away exe (W31-B)'
$tmp0 = Join-Path $env:TEMP ('doctor-w31-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp0 | Out-Null
try {
  $csc0 = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  $hcs = Join-Path $tmp0 'doctor-main.cs'; [IO.File]::WriteAllText($hcs, $harness, (New-Object Text.UTF8Encoding($false))); $srcs += $hcs
  $exe0 = Join-Path $tmp0 'doctor.exe'
  $cout = & $csc0 /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.DoctorMain "/out:$exe0" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  Check "0. the harness (dash\src + the doctor harness, $($srcs.Count) files) compiles (C# 5)" (Test-Path $exe0)
  if (-not (Test-Path $exe0)) { ($cout -split "`n" | Select-String 'error' | Select-Object -First 8 | Out-String) }
  else {
    $p0 = Start-Process -FilePath $exe0 -ArgumentList @("`"$tmp0`"") -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$tmp0\out.txt" -RedirectStandardError "$tmp0\err.txt"
    $out0 = @(Get-Content "$tmp0\out.txt" -Encoding UTF8 -ErrorAction SilentlyContinue)
    $out0 | Where-Object { $_ -notmatch '^\d+ passed, \d+ failed' }
    $script:pass += @($out0 | Where-Object { $_ -match '^\s+ok ' }).Count; $script:fail += @($out0 | Where-Object { $_ -match '^\s+FAIL ' }).Count
    Check '0. the harness ran to the end' (@($out0 | Where-Object { $_ -match '^\d+ passed, \d+ failed' }).Count -eq 1)
    if (-not (@($out0 | Where-Object { $_ -match '^\d+ passed' }).Count)) { Get-Content "$tmp0\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 8 }
  }
  # source: the wiring the harness cannot see
  $doc = [IO.File]::ReadAllText((Join-Path $root 'dash\src\doctor.cs')); $ird = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  $code0 = [regex]::Replace($doc, '(?m)//.*$', '')
  Check '0. irdash routes /api/do?c=doctorfix to Doctor.Press (JSON), a repeat gets Doctor.LastPress' ($ird -match 'if \(dc == "doctorfix"\) \{ int fc; string fj = Doctor\.Press\(da, out fc\)' -and $ird -match 'dc == "doctorfix" \? Doctor\.LastPress\(\)')
  Check '0. the idle time is the nightly''s own reading (Nightly.IdleMinutes, GetLastInputInfo)' ($doc -match 'IdleSec = delegate \{ return Nightly\.IdleMinutes\(\) \* 60; \}')
  Check '0. the 20 s missing-app look waits too while Peter is here (QuickMissing: PeterHere)' ($doc -match 'static bool QuickMissing\(\)\s*\{[^}]*if \(PeterHere\(\)\) return false;')
  Check '0. W57: held re-arms t.Missing, so an app missing through a hold waits the 45 s again after it' ($doc -match 'if \(t\.Missing == DateTime\.MinValue \|\| held\) t\.Missing = now;')
  Check '0. the iRacing drive''s ask is a label (DISK n GB LEFT), no "ask Claude" in any ask' ($doc -match 'it\.Ask = "DISK " \+ Gb\(free\) \+ " GB LEFT"' -and $code0 -notmatch 'Ask = "[^"]*[Cc]laude' -and $code0 -notmatch 'Giveup = "[^"]*[Cc]laude')
  Check '0. C# 5 only in doctor.cs (no $"", ?., nameof, out var)' ($code0 -notmatch '(^|[\s(=,+])\$"|\?\.[A-Za-z]|nameof\(|out var ')
} finally {
  Remove-Item $tmp0 -Recurse -Force -ErrorAction SilentlyContinue
}

$liveWt = Get-WorktreeRefusal
if ($liveWt) { "1-2. live part $liveWt" }
else {
Assert-RigFree
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class DocT {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  public static IntPtr Find(string title, int pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate (IntPtr h, IntPtr l) {
      uint p; GetWindowThreadProcessId(h, out p);
      if ((int)p != pid || !IsWindowVisible(h)) return true;
      var t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.ToString() == title) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static string ClassOf(IntPtr h) { var s = new StringBuilder(64); GetClassName(h, s, 64); return s.ToString(); }
}
'@

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP 'paddock-c04'
New-Item -ItemType Directory -Force $tmp | Out-Null
$ownExe = Join-Path $tmp 'stray-own.exe'
$otherExe = Join-Path $tmp 'stray-other.exe'
$ownerFile = Join-Path $root 'dash\stray-owner.txt'
$title = 'C:\Users\peter\AppData\Local\irdashies\app-0.0.0-test\irdashies.exe'
$text = 'Windows cannot access the specified device, path, or file. The overlays app was updating.'
$decoyTitle = 'C:\Windows\System32\notepad.exe'
$src = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
class Stand {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int MessageBox(IntPtr h, string text, string cap, uint type);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("kernel32.dll")] static extern uint GetCurrentProcessId();
  static IntPtr Find(string title) {
    IntPtr found = IntPtr.Zero; uint me = GetCurrentProcessId();
    EnumWindows(delegate (IntPtr h, IntPtr l) {
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (pid != me) return true;
      StringBuilder t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.ToString() == title) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  static void Show(string title, string text, int x, int y, IntPtr prev) {
    Thread box = new Thread(delegate () { MessageBox(IntPtr.Zero, text, title, 0); });
    box.IsBackground = true; box.SetApartmentState(ApartmentState.STA); box.Start();
    IntPtr h = IntPtr.Zero;
    for (int i = 0; i < 100 && h == IntPtr.Zero; i++) { Thread.Sleep(30); h = Find(title); }
    if (h != IntPtr.Zero) SetWindowPos(h, IntPtr.Zero, x, y, 0, 0, 0x0001 | 0x0004 | 0x0010);
    for (int i = 0; i < 10; i++) { SetForegroundWindow(prev); Thread.Sleep(30); if (GetForegroundWindow() == prev) break; }
    box.Join();
  }
  static int Main(string[] args) {
    if (args.Length < 4) return 2;
    int x = int.Parse(args[0]), y = int.Parse(args[1]);
    IntPtr prev = GetForegroundWindow();
    Thread decoy = null;
    if (args.Length > 4 && args[4] == "decoy") {
      decoy = new Thread(delegate () { Show(@"C:\Windows\System32\notepad.exe", "leave this window", x, y + 200, prev); });
      decoy.IsBackground = true; decoy.SetApartmentState(ApartmentState.STA); decoy.Start();
      Thread.Sleep(200);
    }
    Show(args[2], args[3], x, y, prev);
    if (decoy != null) decoy.Join();
    return 0;
  }
}
'@
$own = $null; $other = $null; $err = $null
$hook = Join-Path $script:LiveRoot 'dash\test-hook.on'
Enter-TestLock 'doctor'   # one live test at a time; released in finally
try {
  # ExtraOwner() only reads stray-owner.txt while the test hook is on (and no real session is)
  Set-Content $hook 'on for the test'
  Section '1. one doctor check closes the stray launcher box and leaves the focus where it was'
  [IO.File]::WriteAllText((Join-Path $tmp 'stand.cs'), $src)
  & $csc /nologo /target:winexe /optimize+ ('/out:' + $ownExe) (Join-Path $tmp 'stand.cs')
  if ($LASTEXITCODE -ne 0) { throw 'stand-in did not compile' }
  Copy-Item $ownExe $otherExe -Force
  $fg0 = [DocT]::GetForegroundWindow()
  # One quoted command line. Start-Process -ArgumentList splits on spaces, which cut the message down to "Windows".
  function Start-Stand($exe, $tail) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $tail
    $psi.UseShellExecute = $false
    return [Diagnostics.Process]::Start($psi)
  }
  $own = Start-Stand $ownExe ('40 1000 "' + $title + '" "' + $text + '" decoy')
  $other = Start-Stand $otherExe ('640 1000 "' + $title + '" "' + $text + '"')
  $hMatch = [IntPtr]::Zero; $hDecoy = [IntPtr]::Zero; $hOther = [IntPtr]::Zero
  for ($i = 0; $i -lt 50; $i++) {
    if ($hMatch -eq [IntPtr]::Zero) { $hMatch = [DocT]::Find($title, $own.Id) }
    if ($hDecoy -eq [IntPtr]::Zero) { $hDecoy = [DocT]::Find($decoyTitle, $own.Id) }
    if ($hOther -eq [IntPtr]::Zero) { $hOther = [DocT]::Find($title, $other.Id) }
    if ($hMatch -ne [IntPtr]::Zero -and $hDecoy -ne [IntPtr]::Zero -and $hOther -ne [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 100
  }
  Check 'the stand-in showed three dialogs' ($hMatch -ne [IntPtr]::Zero -and $hDecoy -ne [IntPtr]::Zero -and $hOther -ne [IntPtr]::Zero)
  Check 'the fake error is a real dialog (class #32770)' ($hMatch -ne [IntPtr]::Zero -and [DocT]::ClassOf($hMatch) -eq '#32770')
  # the box takes the focus when it opens; the stand-in puts it back. Give that a moment, then put it back ourselves if needed.
  $fgBack = $false
  for ($i = 0; $i -lt 20; $i++) {
    $fg = [DocT]::GetForegroundWindow()
    if ($fg -ne $hMatch -and $fg -ne $hDecoy -and $fg -ne $hOther) { $fgBack = $true; break }
    [DocT]::SetForegroundWindow($fg0) | Out-Null
    Start-Sleep -Milliseconds 50
  }
  Check 'the fake dialog is not the focus before the check' $fgBack
  $rect = New-Object DocT+RECT
  if ($hMatch -ne [IntPtr]::Zero -and [DocT]::GetWindowRect($hMatch, [ref]$rect)) {
    $w = [Math]::Max(1, $rect.R - $rect.L); $hh = [Math]::Max(1, $rect.B - $rect.T)
    $bmp = New-Object System.Drawing.Bitmap $w, $hh
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($rect.L, $rect.T, 0, 0, (New-Object System.Drawing.Size $w, $hh))
    $bmp.Save((Join-Path $shots 'c04-stray.png'))
    $g.Dispose(); $bmp.Dispose()
  }
  $fgBefore = [DocT]::GetForegroundWindow().ToInt64()
  [IO.File]::WriteAllText($ownerFile, "stray-own`r`n")
  for ($i = 0; $i -lt 40; $i++) { $d = J '/doctor'; if (-not $d.running) { break }; Start-Sleep -Milliseconds 250 }
  $null = Invoke-WebRequest -UseBasicParsing "$api/api/doctor/run?quiet=1" -TimeoutSec 8
  $goneAt = $null
  for ($i = 0; $i -lt 80; $i++) {
    if (-not [DocT]::IsWindow($hMatch)) { $goneAt = $i; break }
    Start-Sleep -Milliseconds 100
  }
  $fgAfter = [DocT]::GetForegroundWindow().ToInt64()
  Check 'the fake dialog is closed within one check' ($hMatch -ne [IntPtr]::Zero -and $goneAt -ne $null -and $goneAt -lt 30)
  Check 'focus unchanged' ($fgAfter -eq $fgBefore)
  Check 'a box with the wrong title is left open' ([DocT]::IsWindow($hDecoy) -and [DocT]::IsWindowVisible($hDecoy))
  Check 'the same title owned by a different process is left open' ([DocT]::IsWindow($hOther) -and [DocT]::IsWindowVisible($hOther))
  $log = ''
  try { $log = [IO.File]::ReadAllText((Join-Path $root 'dash\irdash.log')) } catch { }
  $tail = if ($log.Length -gt 4000) { $log.Substring($log.Length - 4000) } else { $log }
  Check 'the doctor logged the title and the text it read' ($tail -match [regex]::Escape($title) -and $tail -match 'updating' -and $tail -match 'closed a launcher error')
} catch {
  $err = $_.Exception.Message
  Check "stopped: $err" $false
} finally {
  Remove-Item -LiteralPath $hook -Force -ErrorAction SilentlyContinue
  Exit-TestLock
  Remove-Item -LiteralPath $ownerFile -Force -ErrorAction SilentlyContinue
  foreach ($p in @($own, $other)) { try { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force } } catch { } }
  Start-Sleep -Milliseconds 200
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Section '2. nothing is left behind'
Check 'the stand-in processes are gone' (@(Get-Process stray-own, stray-other -ErrorAction SilentlyContinue).Count -eq 0)
Check 'the test owner file is gone' (-not (Test-Path $ownerFile))
}
''
"$pass passed, $fail failed. Pictures in $shots"
exit $fail
