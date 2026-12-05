# The iPhone app (P1): irdash's phone side (dash\src\phone.cs) and the app (dash\www\phone) in headless Chrome at iPhone size.
#   1. the gate: no token = 401 for anything but the app itself and /phone/pair; the test hooks and /phone/qr are 404 from "a phone"
#      (?asphone=1 makes irdash treat this PC as a phone, stricter only)
#   2. pairing: a one-time code from /phone/qr (test hook), wrong code 403, right code = token (+cookie), the code is used up,
#      token works as a header and an HttpOnly cookie, never as ?t= (W0-2), revoke = 401 again; the real LAN address when Peter has allowed it
#   3. the QR code decodes back to the app URL (a decoder written here: format info, unmask, zigzag read, Reed-Solomon check, bytes)
#   4. /api/do?c=key: only deck keys (keys\keys.map), nothing else runs
#   5. the app at 393x852: every page drawn, every button is a deck command (build-deck.ps1 keys / plugin.html commands), tap targets
#      >= 44 px, no overlaps, no JS errors, dry-run presses record the exact /api/do call, x2 keys ask again, the pair screen on 401
#   6. driving mode (pretend session): START keys and PC keys gone, replay dim, HOME's main button is RESET CAR
#   7. (PH-2) the layout of every screen on an iPhone SE, 14, 15 and Pro Max, portrait, and landscape, with the notch / Dynamic Island / home
#      indicator insets: nothing covered by the bars, scrolled to the end the last thing is fully above the tab bar, nothing wider than the
#      screen, no clipped or overlapping text, every control 48 px, every control sends what it says, no JS errors, no banned words
#      (docs\COPY-RULES.md). The data comes from tests\phone-layout.js (long names, many laps, every state), not from the PC.
# Pictures: tests\shots\phone-*.png (live app), tests\shots\phone2-<screen>-<size>.png and phone2-sheet*.png (layout). Needs the deployed irdash.
#   -LayoutOnly   section 7 only: static files and fixtures, never touches the sim, the hook or the rig, so it may run while Peter races.
# Sections 1-6 never while Peter races (guard.ps1).
#   -Unit         (W34-C) the phone's server offline: dash\src compiled with the C# below into a throw-away exe in %TEMP% that drives
#                 Phone.Route / Refusal on a throw-away folder (no listener, no port, no irdash): each pairing refusal's code and label, the pc
#                 field, the 90-day expiry (401 code revoked), FORGET's answer, the replay guard (W35-B: a replay yes, live on track no, the garage yes),
#                 the clock sanity of the 90-day forget and torn tick values (W35-B), the one log line.
param([switch]$LayoutOnly, [switch]$Unit, [switch]$Reverse, [string]$Api = '', [string[]]$Size = @(), [string[]]$Screen = @())   # -Size 375x667,852x393 / -Screen setup,clip: only those (to look at one thing quickly)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'guard.ps1')
if ($Unit) {
  Assert-RigFree -Offline      # no irdash, no hook, no port: an offline part, so it may run from a worktree
  try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
  $root = Split-Path -Parent $PSScriptRoot
  $script:ok = 0; $script:fail = 0
  function UCheck($name, $cond, $detail = '') { if ($cond) { $script:ok++; Write-Output "  ok    $name" } else { $script:fail++; Write-Output "  FAIL  $name $detail" } }
  $tmp = Join-Path $env:TEMP ('phone-unit-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
  $main = @'
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Web.Script.Serialization;
namespace IRDash
{
    static class PhoneUnitMain
    {
        static int pass, fail;
        static void Ok(string what, bool cond, string why) { if (cond) { pass++; Console.WriteLine("  ok    " + what); } else { fail++; Console.WriteLine("  FAIL  " + what + "  (" + why + ")"); } }
        static readonly JavaScriptSerializer J = new JavaScriptSerializer();
        static Dictionary<string, object> Obj(string j) { try { return J.DeserializeObject(j) as Dictionary<string, object>; } catch { return null; } }
        static Dictionary<string, string> D(params string[] kv) { var d = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase); for (int i = 0; i + 1 < kv.Length; i += 2) d[kv[i]] = kv[i + 1]; return d; }
        static void F(string name, object v) { typeof(Phone).GetField(name, BindingFlags.NonPublic | BindingFlags.Static).SetValue(null, v); }
        static object G(string name) { return typeof(Phone).GetField(name, BindingFlags.NonPublic | BindingFlags.Static).GetValue(null); }
        static string Sha(string s) { using (SHA256 h = SHA256.Create()) { StringBuilder sb = new StringBuilder(); foreach (byte x in h.ComputeHash(Encoding.UTF8.GetBytes(s))) sb.Append(x.ToString("x2")); return sb.ToString(); } }
        static int code; static string extra;
        static Dictionary<string, object> Pair(string c) { string b = Phone.Route("/phone/pair", D("code", c, "name", "Test unit"), D("User-Agent", "iPhone"), false, 8199, out code, out extra); return Obj(b); }
        static string Fresh() { F("code", "424242"); F("codeUntil", DateTime.UtcNow.AddMinutes(10)); F("codeUsed", false); F("codeUses", 0); F("codeFails", 0); F("badTries", 0); F("lockedUntil", DateTime.MinValue); return "424242"; }
        static string Hdr(Dictionary<string, object> p) { return p != null && p.ContainsKey("token") ? (string)p["token"] : ""; }

        static int Main(string[] args)
        {
            string dir = args[0], dash = Path.Combine(dir, "dash"); Directory.CreateDirectory(dash);
            Log.FilePath = Path.Combine(dir, "irdash.log");
            Phone.Init(dir, dash);

            Console.WriteLine("1. pairing refusals: a code and the label, never a sentence");
            string c = Fresh();
            Dictionary<string, object> r = Pair("111111");
            Ok("a wrong code: 403 {ok:false, code wrong, label WRONG CODE}", code == 403 && r != null && !(bool)r["ok"] && (string)r["code"] == "wrong" && (string)r["label"] == "WRONG CODE", code + " " + J.Serialize(r));
            r = Pair("");
            Ok("no code at all: wrong too", code == 403 && (string)r["code"] == "wrong", J.Serialize(r));
            r = Pair(c); string tok = Hdr(r);
            Ok("the right code pairs: 200 with a 48-hex token", code == 200 && (bool)r["ok"] && tok.Length == 48, J.Serialize(r));
            F("codeUntil", DateTime.UtcNow.AddSeconds(-1));
            r = Pair(c);
            Ok("the same code after its 10 minutes: code expired, label CODE EXPIRED · SCAN AGAIN", code == 403 && (string)r["code"] == "expired" && (string)r["label"] == "CODE EXPIRED · SCAN AGAIN", J.Serialize(r));
            Fresh(); F("codeUsed", true);
            Ok("a spent code (3 pairings): expired", (string)Pair(c)["code"] == "expired", "");
            Fresh(); ((List<string>)G("oldCodes")).Add("515151");
            Ok("a code the top screen replaced with a newer one: expired, and it counts no wrong try", (string)Pair("515151")["code"] == "expired" && (int)G("badTries") == 0, "");
            Fresh();
            string seven = ""; for (int i = 0; i < 7; i++) seven += (string)Pair("00000" + i)["code"] + " ";
            r = Pair("000009");
            Ok("tries 1 to 7 wrong, the 8th wrong try locks: code locked, label LOCKED · TRY IN 60 S", seven.Trim() == "wrong wrong wrong wrong wrong wrong wrong" && (string)r["code"] == "locked" && (string)r["label"] == "LOCKED · TRY IN 60 S", seven + J.Serialize(r));
            F("code", "434343"); F("codeUntil", DateTime.UtcNow.AddMinutes(10)); F("codeUsed", false);
            Ok("while locked even the right code: locked", (string)Pair("434343")["code"] == "locked" && code == 403, "");
            string all = Phone.Route("/phone/pair", D("code", "1"), D("User-Agent", "x"), false, 8199, out code, out extra);
            Ok("no sentence in a refusal (no full stop, no 'Scan the code'), the label in caps with the middle dot", all.IndexOf('.') < 0 && all.IndexOf("Scan the code", StringComparison.Ordinal) < 0 && all.IndexOf('—') < 0, all);
            Ok("Label: wrong, expired, locked, revoked; anything else WRONG CODE", Phone.Label("wrong") == "WRONG CODE" && Phone.Label("revoked") == "FORGOTTEN BY THE PC" && Phone.Label("x") == "WRONG CODE", "");

            Console.WriteLine("2. a paired phone, FORGET, and 90 days unseen");
            string id; string ans = Phone.Refusal(D("X-Paddock-Token", tok), out id);
            Ok("the token as a header: no refusal, the phone's short id (8 hex)", ans == null && System.Text.RegularExpressions.Regex.IsMatch(id, "^[0-9a-f]{8}$"), ans + " " + id);
            Ok("no token: 401 body {pair:true} with no code", Phone.Refusal(D(), out id) == "{\"pair\":true}", "");
            Ok("a token never paired: {pair:true}, no code", Phone.Refusal(D("X-Paddock-Token", new string('1', 48)), out id) == "{\"pair\":true}", "");
            Phone.Refusal(D("X-Paddock-Token", tok), out id);
            Phone.Route("/phone/revoke", D("id", id), D(), false, 8199, out code, out extra);
            ans = Phone.Refusal(D("X-Paddock-Token", tok), out id); r = Obj(ans);
            Ok("after FORGET the token: {pair:true, code revoked, label FORGOTTEN BY THE PC}", r != null && (bool)r["pair"] && (string)r["code"] == "revoked" && (string)r["label"] == "FORGOTTEN BY THE PC", ans);
            string fg = File.Exists(Path.Combine(dash, "phone-forgotten.txt")) ? File.ReadAllText(Path.Combine(dash, "phone-forgotten.txt")) : "";
            Ok("phone-forgotten.txt keeps the hash, never the token", fg.Contains(Sha(tok)) && !fg.Contains(tok), fg);

            // a file with two phones: one seen 91 days ago, one 89
            string t91 = new string('a', 48), t89 = new string('b', 48);
            long now = DateTime.UtcNow.Ticks, d91 = DateTime.UtcNow.AddDays(-91).Ticks, d89 = DateTime.UtcNow.AddDays(-89).Ticks;
            File.WriteAllText(Path.Combine(dash, "phone-tokens.txt"), "aaaa0091\t" + Sha(t91) + "\tOld phone\t" + d91 + "\t" + d91 + "\r\nbbbb0089\t" + Sha(t89) + "\tRecent\t" + d89 + "\t" + d89 + "\r\n");
            Phone.Init(dir, dash);
            ans = Phone.Refusal(D("X-Paddock-Token", t91), out id); r = Obj(ans);
            Ok("a phone not seen for 91 days: 401 code revoked (forgotten when the file is read)", r != null && (string)r["code"] == "revoked", ans);
            Ok("a phone seen 89 days ago still works", Phone.Refusal(D("X-Paddock-Token", t89), out id) == null && id == "bbbb0089", id);
            string devs = Phone.Route("/phone/devices", D(), D(), false, 8199, out code, out extra);
            Ok("/phone/devices: the 91-day row is gone, the 89-day one stays", !devs.Contains("aaaa0091") && devs.Contains("bbbb0089"), devs);
            // while irdash runs: the same phone goes unseen for 91 days
            foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-91));
            ans = Phone.Refusal(D("X-Paddock-Token", t89), out id);
            Ok("a phone that goes 91 days unseen while irdash runs: 401 code revoked, its row gone", ans != null && ans.Contains("\"revoked\"") && !Phone.Route("/phone/devices", D(), D(), false, 8199, out code, out extra).Contains("bbbb0089"), ans);
            Ok("Phone.ForgetDays is 90", Phone.ForgetDays == 90, "");

            Console.WriteLine("2b. W35-B: the clock and torn tick values");
            string tokens = Path.Combine(dash, "phone-tokens.txt"), fgf = Path.Combine(dash, "phone-forgotten.txt");
            string t400 = new string('c', 48); long d400 = DateTime.UtcNow.AddDays(-400).Ticks;
            File.WriteAllText(tokens, "cccc0400\t" + Sha(t400) + "\tClock\t" + d400 + "\t" + d400 + "\r\n");
            Phone.Clock = () => DateTime.UtcNow.AddHours(-2);      // now is earlier than the file's last write: the clock is not to be trusted
            Phone.Init(dir, dash);
            ans = Phone.Refusal(D("X-Paddock-Token", t400), out id);
            fg = File.Exists(fgf) ? File.ReadAllText(fgf) : "";
            Ok("a Seen 400 days back, now earlier than the device file: forgets nobody (the phone still works, its hash not in phone-forgotten.txt)", ans == null && id == "cccc0400" && !fg.Contains(Sha(t400)), ans + " " + id);
            Phone.Clock = null;
            foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-400));
            F("wallAtStart", DateTime.UtcNow.AddDays(-2));      // the wall clock moved 2 days more than the monotonic one since start: it jumped
            ans = Phone.Refusal(D("X-Paddock-Token", t400), out id);
            Ok("the wall clock jumped while irdash ran: forgets nobody", ans == null && id == "cccc0400", ans);
            foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-400));
            ans = Phone.Refusal(D("X-Paddock-Token", t400), out id);
            Ok("W39-B after the re-baseline the forget is held off 24 h of monotonic time: the next call, clock stable, still forgets nobody", ans == null && id == "cccc0400", ans);
            Phone.MonoAdd = Phone.MonoAdd + TimeSpan.FromHours(25);
            foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-400));      // the held call touched Seen
            ans = Phone.Refusal(D("X-Paddock-Token", t400), out id);
            Ok("W36-A/W39-B after 24 h of monotonic time with the clock stable, the forget runs again (no restart needed; 401 code revoked)", ans != null && ans.Contains("\"revoked\""), ans);
            // W42-A: a PC that sleeps every night drifts every day (2 h here, 100 simulated days). A running hold is not renewed by the next
            // drift, so it ends and the 90-day forget runs on a call between two drifts (10 h of monotonic time in, 12 h on).
            string t100 = new string('6', 48); long d100 = DateTime.UtcNow.AddDays(-1).Ticks;      /* recent: Init must not forget it */ double wallOff = 0; int forgotDay = -1; bool wrongEarly = false;
            File.WriteAllText(tokens, "dddd0100\t" + Sha(t100) + "\tNightly\t" + d100 + "\t" + d100 + "\r\n"); File.Delete(fgf);
            Phone.Init(dir, dash); F("holdUntil", TimeSpan.Zero);
            Phone.Clock = () => DateTime.UtcNow.AddHours(wallOff);
            for (int day = 1; day <= 100 && forgotDay < 0; day++)
            {
                wallOff += 2; Phone.MonoAdd = Phone.MonoAdd + TimeSpan.FromHours(10);      // the drift call: the wall clock ran 2 h ahead of the monotonic one
                foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-400));
                ans = Phone.Refusal(D("X-Paddock-Token", t100), out id);
                if (ans != null) wrongEarly = true;      // the drift call itself never forgets
                Phone.MonoAdd = Phone.MonoAdd + TimeSpan.FromHours(12);
                foreach (object o in (System.Collections.IList)G("devices")) o.GetType().GetField("Seen").SetValue(o, DateTime.UtcNow.AddDays(-400));
                ans = Phone.Refusal(D("X-Paddock-Token", t100), out id);
                if (ans != null && ans.Contains("\"revoked\"")) forgotDay = day;
            }
            Phone.Clock = null;
            Ok("W42-A a 2 h drift once per simulated day for 100 days: the running hold is not renewed, the 90-day forget still runs (day " + forgotDay + ")", forgotDay > 0 && !wrongEarly, forgotDay + " " + wrongEarly + " " + ans);
            string tY = new string('8', 48); long dY = DateTime.UtcNow.AddDays(-1).Ticks;
            File.WriteAllText(tokens, "yyyy0001\t" + Sha(tY) + "\tYear\t" + dY + "\t" + dY + "\r\n"); File.Delete(fgf);
            Phone.Clock = () => DateTime.UtcNow.AddDays(400);      // the clock fixed a year forward: every phone looks unseen
            Phone.Init(dir, dash);
            bool kept = true; string last3 = "";
            for (int i = 0; i < 3; i++) { last3 = Phone.Refusal(D("X-Paddock-Token", tY), out id); if (last3 != null || id != "yyyy0001") kept = false; }
            Phone.Clock = null;
            Ok("W39-B the clock 400 days forward, three Prunes: nothing forgotten (the phone still works)", kept, last3);
            string tA = new string('d', 48), tB = new string('e', 48), tC = new string('f', 48), tG = new string('9', 48), tS = new string('7', 48);
            File.WriteAllText(fgf, Sha(tA) + "\t9999999999999999999\r\n" + Sha(tB) + "\t9000000000000000000\r\n" + Sha(tC) + "\t-5\r\n" + Sha(tG) + "\t" + DateTime.UtcNow.Ticks + "\r\n");
            File.WriteAllText(tokens, "eeee0001\t" + Sha(tS) + "\tTorn\t9999999999999999999\t9000000000000000000\r\n");
            string threw = "";
            try { Phone.Init(dir, dash); } catch (Exception ex) { threw = ex.Message; }
            var fd = (Dictionary<string, long>)G("forgotten");
            Ok("a forgotten line with ticks 9999999999999999999 (and one out of range, one negative) is skipped, the good one kept, no exception", threw == "" && fd.Count == 1 && fd.ContainsKey(Sha(tG)), threw + " " + fd.Count);
            Ok("those skipped hashes are plain never-paired phones ({pair:true}), the good one is revoked", Phone.Refusal(D("X-Paddock-Token", tA), out id) == Phone.NeedPair && Phone.Refusal(D("X-Paddock-Token", tB), out id) == Phone.NeedPair && Phone.Refusal(D("X-Paddock-Token", tG), out id).Contains("\"revoked\""), "");
            Ok("a device line with torn Since and Seen loads (Seen falls back) and works", Phone.Refusal(D("X-Paddock-Token", tS), out id) == null && id == "eeee0001", id);
            fd[new string('0', 64)] = long.MaxValue; threw = "";
            try { Phone.Route("/phone/devices", D(), D(), false, 8199, out code, out extra); } catch (Exception ex) { threw = ex.Message; }
            Ok("a tick value past DateTime's range in memory: Prune on the request path does not throw", threw == "", threw);
            fd.Remove(new string('0', 64));
            File.Delete(tokens); File.Delete(fgf); Phone.Init(dir, dash);      // the sections below start with no phone

            Console.WriteLine("3. where the PC is, and RIG's PHONE row");
            r = Obj(Phone.PcJson(8199));
            Ok("pc: {ip, port 8199}", r != null && r.ContainsKey("ip") && r["ip"] is string && (int)r["port"] == 8199, Phone.PcJson(8199));
            r = Obj(Phone.RigJson());
            Ok("RigJson before the permission: allowed false, ip empty, paired 0", r != null && !(bool)r["allowed"] && (string)r["ip"] == "" && (int)r["paired"] == 0, Phone.RigJson());

            Console.WriteLine("4. the replay guard and the log line");
            // W35-B the rule table: (session, on track, replay flag) -> rp* from the phone
            Ok("rp* live on track, no replay: refused (nothing moves the view he drives with)", !Gate.PhoneMayWhileSession("rpplay", null, true, true, false) && !Gate.PhoneMayWhileSession("rpjump", "5", true, true, false), "");
            Ok("rp* in a replay he started, even of an on-track moment: allowed", Gate.PhoneMayWhileSession("rpplay", null, true, true, true) && Gate.PhoneMayWhileSession("rplive", null, true, true, true) && Gate.PhoneMayWhileSession("rpjump", "5", true, false, true), "");
            Ok("rp* in the garage or a tow (off track, no replay): allowed", Gate.PhoneMayWhileSession("rpplay", null, true, false, false) && Gate.PhoneMayWhileSession("rplive", null, true, false, false), "");
            Ok("rp* without a session: not this guard's yes, replay flag or not (replay.cs needs a session anyway)", !Gate.PhoneMayWhileSession("rpplay", null, false, false, false) && !Gate.PhoneMayWhileSession("rpplay", null, false, true, true), "");
            Ok("keys and SOUND are as before, whatever the track or the replay", Gate.PhoneMayWhileSession("key", "tow", true, true, false) && !Gate.PhoneMayWhileSession("key", "rig-on", true, false, true) && Gate.PhoneMayWhileSession("sndvol", "50", true, true, false) && !Gate.PhoneMayWhileSession("rig-on", null, true, false, true), "");
            RigState.Feed(true, true, true, true);
            bool inReplay = RigState.Replaying && Gate.PhoneMayWhileSession("rpplay", null);
            RigState.Feed(true, true, true, false);
            bool live = !RigState.Replaying && !Gate.PhoneMayWhileSession("rpplay", null);
            RigState.Feed(false, false, false);
            Ok("the SDK frame's replay flag reaches the guard (RigState.Feed): on track in a replay yes, on track live no", inReplay && live, inReplay + " " + live);
            Ok("one line: phone: <short id> <command> <key>", Phone.CommandLine("1a2b3c4d", "key", "pit-tires") == "phone: 1a2b3c4d key pit-tires", Phone.CommandLine("1a2b3c4d", "key", "pit-tires"));
            Ok("typed text, a name or a token never reaches the line", Phone.CommandLine("1a2b3c4d", "mdfindcar", "Peter Smith") == "phone: 1a2b3c4d mdfindcar" && Phone.CommandLine(tok, "x y", tok) == "phone: ? ?", Phone.CommandLine(tok, "x y", tok));
            Log.Flush(3000);
            string log = File.Exists(Log.FilePath) ? File.ReadAllText(Log.FilePath) : "";
            Ok("the log: pairing refusals and the 90-day forget are written, no token anywhere", log.Contains("phone: pairing refused (code expired)") && log.Contains("phone: forgot aaaa0091 (not seen for 90 days)") && !log.Contains(tok) && !log.Contains(t89), log.Length + " chars");
            Console.WriteLine("result: " + pass + " ok, " + fail + " FAIL");
            return fail > 0 ? 1 : 0;
        }
    }
}
'@
  try {
    $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
    $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
    $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
    $mf = Join-Path $tmp 'phone-unit-main.cs'; [IO.File]::WriteAllText($mf, $main)
    $exe = Join-Path $tmp 'phone-unit.exe'
    Write-Output 'W34-C the phone''s server (offline)'
    $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.PhoneUnitMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll @($srcs + $mf) 2>&1 | Out-String
    UCheck "dash\src ($($srcs.Count) files) and the unit compile (C# 5)" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)
    if (Test-Path $exe) {
      $out = & $exe $tmp | Out-String
      foreach ($l in ($out -split "`r?`n")) {
        if ($l -match '^\s+ok\s+(.*)$') { $script:ok++; "  ok    $($Matches[1])" } elseif ($l -match '^\s+FAIL\s+(.*)$') { $script:fail++; "  FAIL  $($Matches[1])" } elseif ($l -match '^\d\. ') { ''; $l }
      }
      UCheck 'the unit ran to the end' ($out -match 'result: \d+ ok')
    }
    ''; '5. source'
    $ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs')); $ph = [IO.File]::ReadAllText((Join-Path $root 'dash\src\phone.cs')); $rs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigstate.cs'))
    UCheck 'irdash: one log line per phone /api/do, before the guards (a refused press is logged too)' ($ir -match 'if \(asPhone\) Log\.W\(Phone\.CommandLine\(phoneId, dc, da\)\);' -and $ir.IndexOf('Log.W(Phone.CommandLine(') -lt $ir.IndexOf('string dg = Gate.GuardDo(dc, da);'))
    UCheck 'irdash: the 401 body is Phone.Refusal''s (code revoked for a forgotten phone)' ($ir -match 'string pr = Phone\.Open\(path\) \? null : Phone\.Refusal\(hdr, out phoneId\);' -and $ir -match 'if \(pr != null\) \{ Send\(s, 401, "application/json", Encoding\.UTF8\.GetBytes\(pr\)')
    UCheck '/phone/state carries pc (PcJson)' ($ph -match 'sb\.Append\(",\\"pc\\":"\)\.Append\(PcJson\(port\)\);')
    UCheck 'the old sentence is gone' ($ph -notmatch 'That code is not right')
    UCheck 'irdash''s session guard still asks the two-argument form, which passes SessionOn, Driving and Replaying (W35-B)' ($rs -match 'PhoneMayWhileSession\(string c, string a\) \{ return PhoneMayWhileSession\(c, a, RigState\.SessionOn, RigState\.Driving, RigState\.Replaying\); \}' -and $rs -match 'return inSession && \(replaying \|\| !onTrack\);')
    $sk = [IO.File]::ReadAllText((Join-Path $root 'dash\src\sdkreader.cs')); $rp = [IO.File]::ReadAllText((Join-Path $root 'dash\src\replay.cs'))
    UCheck 'W35-B every SDK frame feeds its IsReplayPlaying to RigState; the deck''s own replay guard (replay.cs Driving) is unchanged' ($sk -match 'RigState\.Feed\(f\.Connected, f\.Connected && f\.Num\("IsOnTrack"\) != 0, fakeUp, f\.Connected && f\.Num\("IsReplayPlaying"\) != 0\);' -and $rp -match 's\.Driving = s\.OnTrack && !s\.Replaying;' -and $rp -match 'if \(s\.Driving\) \{ Log\.W\("replay: " \+ c \+ " - you are driving, nothing sent"\); KeyMsg\.Set\("replay", "NOT WHILE DRIVING", "no"\); return false; \}')
  } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
  ''; "phone-test -Unit: $($script:ok) ok, $($script:fail) FAIL"
  if ($script:fail -gt 0) { exit 1 }
  exit 0
}
if (-not $LayoutOnly) { Assert-RigFree }
$root = Split-Path -Parent $PSScriptRoot
# -Api (F2): a pretend irdash that serves dash\www (tests\tools\pretend-irdash.ps1 -Www); -LayoutOnly reads only static files and fixtures
$api = if ($Api) { $Api.TrimEnd('/') } else { 'http://localhost:8199' }
$shots = Join-Path $PSScriptRoot 'shots'; New-Item -ItemType Directory -Force $shots | Out-Null
$script:ok = 0; $script:fail = 0
function Check($name, $cond, $detail = '') { if ($cond) { $script:ok++; Write-Output "  ok    $name" } else { $script:fail++; Write-Output "  FAIL  $name $detail" } }
function Section($t) { if (-not $LayoutOnly) { Assert-RigFree -Where $t }; Write-Output ''; Write-Output $t }
function Assert-RigFreeIf { if (-not $LayoutOnly) { Assert-RigFree -Where 'layout' } }
# a request that reports the status code instead of throwing
function Http($u, $headers = @{}) {
  try { $r = Invoke-WebRequest -UseBasicParsing $u -Headers $headers -TimeoutSec 30; return @{ code = [int]$r.StatusCode; body = $r.Content; headers = $r.Headers } }
  catch { $resp = $_.Exception.Response; if ($resp) { $ed = ""; try { if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $ed = [string]$_.ErrorDetails.Message } } catch { }; $bd = $ed; if ($bd.Length -eq 0) { try { $st = $resp.GetResponseStream(); if ($st.CanSeek) { $st.Position = 0 }; $sr = New-Object IO.StreamReader($st); $bd = $sr.ReadToEnd() } catch { } }; return @{ code = [int]$resp.StatusCode; body = $bd; headers = @{} } }; return @{ code = 0; body = $_.Exception.Message; headers = @{} } }
}
# a bare request with any Host header (Invoke-WebRequest will not set Host): the status code only
function RawStatus($path, $hostHeader, $extra = '') {
  $c = New-Object Net.Sockets.TcpClient('127.0.0.1', 8199); $s = $c.GetStream(); $s.ReadTimeout = 5000
  $b = [Text.Encoding]::ASCII.GetBytes("GET $path HTTP/1.1`r`nHost: $hostHeader`r`n$($extra)Connection: close`r`n`r`n"); $s.Write($b, 0, $b.Length)
  $sr = New-Object IO.StreamReader($s); $line = $sr.ReadLine(); $c.Close()
  if ($line -match '^HTTP/1\.1 (\d+)') { return [int]$Matches[1] }; return 0
}

# ---- headless Chrome (DevTools protocol), iPhone 15 size portrait ----
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$script:cdp = $null
function Cdp-Open($url, $w = 393, $h = 852, $port = 9378) {
  $prof = Join-Path $env:TEMP ('phone-test-chrome-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
  $p = Start-Process -FilePath $chrome -ArgumentList @('--headless=new', '--disable-gpu', '--no-first-run', "--user-data-dir=$prof", "--remote-debugging-port=$port", "--window-size=$w,$h", '--hide-scrollbars', 'about:blank') -PassThru -WindowStyle Hidden
  try { $p.PriorityClass = 'BelowNormal' } catch { }
  $page = $null
  for ($i = 0; $i -lt 50 -and -not $page; $i++) { Start-Sleep -Milliseconds 200; try { $arr = Invoke-RestMethod "http://127.0.0.1:$port/json"; foreach ($x in $arr) { if ($x.type -eq 'page') { $page = $x; break } } } catch { } }
  if (-not $page) { throw 'headless Chrome did not start' }
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $null = $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, [Threading.CancellationToken]::None).Wait()
  $script:cdp = @{ ws = $ws; proc = $p; prof = $prof; id = 0; errors = New-Object System.Collections.Generic.List[string] }
  $null = Cdp 'Page.enable' @{}
  $null = Cdp 'Runtime.enable' @{}
  $metrics = @{ width = $w; height = $h; deviceScaleFactor = 2; mobile = $true }
  if ($w -gt $h) { $metrics.screenOrientation = @{ type = 'landscapePrimary'; angle = 90 } } else { $metrics.screenOrientation = @{ type = 'portraitPrimary'; angle = 0 } }
  $null = Cdp 'Emulation.setDeviceMetricsOverride' $metrics
  $null = Cdp 'Emulation.setUserAgentOverride' @{ userAgent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' }
  $null = Cdp 'Page.navigate' @{ url = $url }
}
function Cdp($method, $params) {
  $c = $script:cdp; $c.id++
  $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = $c.id; method = $method; params = $params } | ConvertTo-Json -Depth 8 -Compress))
  $null = $c.ws.SendAsync([ArraySegment[byte]]$bytes, 'Text', $true, [Threading.CancellationToken]::None).Wait()
  while ($true) {
    $buf = New-Object byte[] 262144; $sb = New-Object Text.StringBuilder
    do { $seg = New-Object ArraySegment[byte] -ArgumentList @(, $buf); $r = $c.ws.ReceiveAsync($seg, [Threading.CancellationToken]::None); $null = $r.Wait(); [void]$sb.Append([Text.Encoding]::UTF8.GetString($buf, 0, $r.Result.Count)) } while (-not $r.Result.EndOfMessage)
    $o = $sb.ToString() | ConvertFrom-Json
    if ($o.method -eq 'Runtime.exceptionThrown') { $c.errors.Add($o.params.exceptionDetails.exception.description) }
    if ($o.id -eq $c.id) { return $o }
  }
}
function Cdp-Eval($expr) { $r = Cdp 'Runtime.evaluate' @{ expression = $expr; awaitPromise = $true; returnByValue = $true }; if ($r.result.exceptionDetails) { return "js error: " + $r.result.exceptionDetails.exception.description }; return $r.result.result.value }
function Cdp-Json($expr) { return (Cdp-Eval "JSON.stringify($expr)") | ConvertFrom-Json }
# the same for an expression that returns a promise (JSON.stringify of a promise is {})
function Cdp-JsonAsync($expr) { $s = Cdp-Eval "(async () => JSON.stringify(await ($expr)))()"; if ("$s" -like 'js error*') { throw "$expr -> $s" }; if ($null -eq $s) { return $null }; return ,($s | ConvertFrom-Json) }
function Cdp-Shot($path) { $s = Cdp 'Page.captureScreenshot' @{ format = 'png' }; [IO.File]::WriteAllBytes($path, [Convert]::FromBase64String($s.result.data)) }
function Cdp-Close() {
  $c = $script:cdp; if (-not $c) { return }; $script:cdp = $null
  try { $c.ws.Dispose() } catch { }
  try { $c.proc | Stop-Process -Force } catch { }
  Start-Sleep -Milliseconds 400
  Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | Where-Object { $_.CommandLine -like "*$($c.prof)*" } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }
  Start-Sleep -Milliseconds 300; try { Remove-Item -LiteralPath $c.prof -Recurse -Force -ErrorAction SilentlyContinue } catch { }
}
function Wait-Until($expr, $secs = 15) { $until = (Get-Date).AddSeconds($secs); while ((Get-Date) -lt $until) { $v = Cdp-Eval $expr; if ($v -eq $true -or $v -eq 'true') { return $true }; Start-Sleep -Milliseconds 300 }; return $false }
# tap targets and overlaps of every visible button on the page as drawn now (the page is 852 tall; buttons further down are scrolled to)
$targetsJs = @'
(() => { const bs = Array.from(document.querySelectorAll('#main button, #main a.btn, #dock button, #tabs button')).filter(b => b.offsetParent !== null && b.getBoundingClientRect().width > 0);
  const rc = document.getElementById('scroll').getBoundingClientRect();   // a row scrolled out of the scroll area is not under the dock, it is clipped
  const r = bs.map(b => { const x = b.getBoundingClientRect(), inMain = b.closest('#main') !== null, tp = inMain ? Math.max(x.top, rc.top) : x.top, bt = inMain ? Math.min(x.bottom, rc.bottom) : x.bottom; return { t: (b.textContent || '').trim().slice(0, 20), w: x.width, h: x.height, l: x.left, r: x.right, tp: tp, bt: bt, off: bt <= tp, tab: b.closest('#tabs') !== null }; });
  const small = r.filter(x => x.w < 47.5 || x.h < 47.5).map(x => x.t + ' ' + Math.round(x.w) + 'x' + Math.round(x.h));
  const bad = []; const m = r.filter(x => !x.tab && !x.off);
  for (let i = 0; i < m.length; i++) for (let j = i + 1; j < m.length; j++) { const a = m[i], b = m[j]; const ox = Math.min(a.r, b.r) - Math.max(a.l, b.l), oy = Math.min(a.bt, b.bt) - Math.max(a.tp, b.tp); if (ox > 2 && oy > 2) bad.push(a.t + ' x ' + b.t); }
  const sc = document.getElementById('scroll'), wide = document.documentElement.scrollWidth > window.innerWidth + 1 || (sc && sc.scrollWidth > sc.clientWidth + 1);
  return { n: r.length, small: small, overlaps: bad, wide: wide }; })()
'@

# ---- the QR decoder (ISO 18004 layout, byte mode, level M, versions 1-6): proves the writer in phone.cs makes a symbol a camera reads ----
function GfMul($x, $y) { $z = 0; for ($i = 7; $i -ge 0; $i--) { $z = ($z -shl 1) -bxor (($z -shr 7) * 0x11D); $z = $z -bxor ((($y -shr $i) -band 1) * $x) }; return $z -band 0xFF }
function RsDivisor($degree) { $res = New-Object int[] $degree; $res[$degree - 1] = 1; $rootv = 1; for ($i = 0; $i -lt $degree; $i++) { for ($j = 0; $j -lt $degree; $j++) { $nx = if ($j + 1 -lt $degree) { $res[$j + 1] } else { 0 }; $res[$j] = (GfMul $res[$j] $rootv) -bxor $nx }; $rootv = GfMul $rootv 2 }; return $res }
function RsRemainder($data, $div) { $res = New-Object int[] $div.Length; foreach ($b in $data) { $factor = $b -bxor $res[0]; for ($i = 0; $i -lt $res.Length - 1; $i++) { $res[$i] = $res[$i + 1] }; $res[$res.Length - 1] = 0; for ($i = 0; $i -lt $res.Length; $i++) { $res[$i] = $res[$i] -bxor (GfMul $div[$i] $factor) } }; return $res }
function Qr-Decode($rows) {
  $n = [int]$rows.Count; $ver = [int](($n - 17) / 4)
  if ($ver -lt 1 -or $ver -gt 6 -or ($n - 17) % 4 -ne 0) { return @{ err = "odd size $n" } }
  $EcPerBlock = @(0, 10, 16, 26, 18, 24, 16); $NumBlocks = @(0, 1, 1, 1, 2, 2, 4); $Raw = @(0, 26, 44, 70, 100, 134, 172)
  $M = New-Object 'bool[,]' $n, $n; $F = New-Object 'bool[,]' $n, $n     # M[y,x] dark; F[y,x] function module
  for ($y = 0; $y -lt $n; $y++) { for ($x = 0; $x -lt $n; $x++) { $M[$y, $x] = $rows[$y][$x] -eq '1' } }
  for ($i = 0; $i -lt $n; $i++) { $F[6, $i] = $true; $F[$i, 6] = $true }
  # (arithmetic inside [a, b] and @(a, b) needs its own brackets: the comma binds tighter than minus in PowerShell)
  $n4 = $n - 4
  foreach ($c in @(@(3, 3), @($n4, 3), @(3, $n4))) { for ($dy = -4; $dy -le 4; $dy++) { for ($dx = -4; $dx -le 4; $dx++) { $xx = $c[0] + $dx; $yy = $c[1] + $dy; if ($xx -ge 0 -and $yy -ge 0 -and $xx -lt $n -and $yy -lt $n) { $F[$yy, $xx] = $true } } } }
  if ($ver -ge 2) { $a = $n - 7; for ($dy = -2; $dy -le 2; $dy++) { for ($dx = -2; $dx -le 2; $dx++) { $yy = $a + $dy; $xx = $a + $dx; $F[$yy, $xx] = $true } } }
  for ($i = 0; $i -le 8; $i++) { $F[$i, 8] = $true; $F[8, $i] = $true }
  for ($i = 0; $i -lt 8; $i++) { $e1 = $n - 1 - $i; $F[8, $e1] = $true; $F[$e1, 8] = $true }
  # the three finders must be there (a 7x7 ring with the 3x3 heart)
  $finders = 0
  foreach ($c in @(@(3, 3), @($n4, 3), @(3, $n4))) { $good = $true; for ($dy = -3; $dy -le 3; $dy++) { for ($dx = -3; $dx -le 3; $dx++) { $d = [math]::Max([math]::Abs($dx), [math]::Abs($dy)); $want = $d -ne 2; $yy = $c[1] + $dy; $xx = $c[0] + $dx; if ($M[$yy, $xx] -ne $want) { $good = $false } } }; if ($good) { $finders++ } }
  # format info (first copy), then its BCH check
  $bits = 0
  for ($i = 0; $i -le 5; $i++) { if ($M[$i, 8]) { $bits = $bits -bor (1 -shl $i) } }
  if ($M[7, 8]) { $bits = $bits -bor (1 -shl 6) }; if ($M[8, 8]) { $bits = $bits -bor (1 -shl 7) }; if ($M[8, 7]) { $bits = $bits -bor (1 -shl 8) }
  for ($i = 9; $i -lt 15; $i++) { $fx = 14 - $i; if ($M[8, $fx]) { $bits = $bits -bor (1 -shl $i) } }
  $fmt = $bits -bxor 0x5412; $data = $fmt -shr 10; $rem = $data
  for ($i = 0; $i -lt 10; $i++) { $rem = ($rem -shl 1) -bxor (($rem -shr 9) * 0x537) }
  $bchOk = ((($data -shl 10) -bor $rem) -eq $fmt)
  $mask = $data -band 7; $ec = $data -shr 3
  # read the data modules, unmasked, in the zigzag order
  $raw = $Raw[$ver]; $bytes = New-Object int[] $raw; $bi = 0
  for ($right = $n - 1; $right -ge 1; $right -= 2) {
    if ($right -eq 6) { $right = 5 }
    for ($vert = 0; $vert -lt $n; $vert++) {
      for ($j = 0; $j -lt 2; $j++) {
        $x = $right - $j; $up = ((($right + 1) -band 2) -eq 0); $y = if ($up) { $n - 1 - $vert } else { $vert }
        if ($F[$y, $x] -or $bi -ge $raw * 8) { continue }
        $inv = switch ($mask) { 0 { ($x + $y) % 2 -eq 0 } 1 { $y % 2 -eq 0 } 2 { $x % 3 -eq 0 } 3 { ($x + $y) % 3 -eq 0 } 4 { ([math]::Floor($x / 3) + [math]::Floor($y / 2)) % 2 -eq 0 } 5 { ($x * $y % 2 + $x * $y % 3) -eq 0 } 6 { (($x * $y % 2 + $x * $y % 3) % 2) -eq 0 } default { ((($x + $y) % 2 + $x * $y % 3) % 2) -eq 0 } }
        $dark = $M[$y, $x]; if ($inv) { $dark = -not $dark }
        if ($dark) { $bytes[[math]::Floor($bi / 8)] = $bytes[[math]::Floor($bi / 8)] -bor (1 -shl (7 - ($bi % 8))) }
        $bi++
      }
    }
  }
  # de-interleave into blocks, check every block's Reed-Solomon remainder, join the data
  $nb = [int]$NumBlocks[$ver]; $ecc = [int]$EcPerBlock[$ver]; $numShort = [int]($nb - $raw % $nb); $shortLen = [int][math]::Floor($raw / $nb); $padAt = $shortLen - $ecc
  $blocks = @(); for ($j = 0; $j -lt $nb; $j++) { $blocks += , (New-Object int[] ($shortLen + 1)) }
  $k = 0
  for ($i = 0; $i -le $shortLen; $i++) { for ($j = 0; $j -lt $nb; $j++) { if ($i -ne $padAt -or $j -ge $numShort) { $blocks[$j][$i] = $bytes[$k]; $k++ } } }
  $div = RsDivisor $ecc; $rsOk = $true; $dataBytes = @()
  for ($j = 0; $j -lt $nb; $j++) {
    $dl = $shortLen - $ecc; if ($j -ge $numShort) { $dl++ }
    $dat = $blocks[$j][0..($dl - 1)]; $e = $blocks[$j][($shortLen + 1 - $ecc)..$shortLen]
    $r = RsRemainder $dat $div
    for ($i = 0; $i -lt $ecc; $i++) { if ($r[$i] -ne $e[$i]) { $rsOk = $false } }
    $dataBytes += $dat
  }
  # mode 0100, 8-bit count, the bytes
  $bs = New-Object Text.StringBuilder; foreach ($b in $dataBytes) { [void]$bs.Append([Convert]::ToString($b, 2).PadLeft(8, '0')) }; $s = $bs.ToString()
  $mode = [Convert]::ToInt32($s.Substring(0, 4), 2); $len = [Convert]::ToInt32($s.Substring(4, 8), 2)
  $out = New-Object byte[] $len; for ($i = 0; $i -lt $len; $i++) { $out[$i] = [Convert]::ToInt32($s.Substring(12 + $i * 8, 8), 2) }
  return @{ text = [Text.Encoding]::UTF8.GetString($out); mode = $mode; ec = $ec; mask = $mask; bch = $bchOk; rs = $rsOk; finders = $finders; ver = $ver }
}

$lock = Join-Path $script:LiveRoot 'dash\deploy.lock'
$hook = Join-Path $script:LiveRoot 'dash\test-hook.on'
# other builders' tests run at the same time and remove the hook file in their own cleanup: put it back before every use
function Hook-On { if (-not (Test-Path $hook)) { New-Item -ItemType File -Force $hook | Out-Null; Start-Sleep -Milliseconds 300 } }
$deck = Get-Content (Join-Path $root 'deck\layout.json') -Raw   # the deck's keys live in deck\layout.json since W3-4 (build-deck.ps1 only draws them); phoneOnly keys are listed there too
$plugin = Get-Content (Join-Path $root 'deck-intro\plugin.html') -Raw
$token = $null; $token2 = $null
if (-not $LayoutOnly) { Enter-TestLock 'the phone test' }   # before the try: a test that could not get the lock must not clean up another test's files
try {
  if (-not $LayoutOnly) {
  Section '1. the gate: a phone without a token'
  Check 'state needs a token (401)' ((Http "$api/phone/state?asphone=1").code -eq 401)
  Check 'a command needs a token (401), nothing runs' ((Http "$api/api/do?c=key&a=mute&asphone=1").code -eq 401)
  Check 'the app itself is open (so it can pair)' ((Http "$api/phone/?asphone=1").code -eq 200 -and (Http "$api/phone/app.js?asphone=1").code -eq 200 -and (Http "$api/phone/icon.png?asphone=1").code -eq 200)
  Check 'the test hook is never there for a phone (404)' ((Http "$api/api/test/frame?asphone=1&IsOnTrack=1").code -eq 404 -and (Http "$api/api/test/end?asphone=1").code -eq 404)
  Check 'the pairing code is never there for a phone (404)' ((Http "$api/phone/qr?asphone=1").code -eq 404)
  Check 'a wrong token is a 401' ((Http "$api/phone/state?asphone=1" @{ 'X-Paddock-Token' = '000000000000000000000000000000000000000000000000' }).code -eq 401)
  Check 'a Host that is not this PC is refused (403)' ((RawStatus '/phone/state' 'evil.example:8199') -eq 403 -and (RawStatus '/phone/state' 'localhost:8199') -eq 200)
  Check 'from this PC without the flag everything still works' ((Http "$api/phone/state").code -eq 200)
  # the last irdash start must not have logged the Phone.Sync error (it ran before Phone.Init set the folders)
  $log = @(Get-Content (Join-Path $root 'dash\irdash.log') -ErrorAction SilentlyContinue)
  $lastStart = -1; for ($i = 0; $i -lt $log.Count; $i++) { if ($log[$i] -match 'irdash starting on port') { $lastStart = $i } }
  $phoneErr = @($log | Select-Object -Skip ([math]::Max(0, $lastStart + 1)) | Where-Object { $_ -match 'phone: Value cannot be null' })
  Check 'irdash logged no phone error since its last start' ($lastStart -ge 0 -and $phoneErr.Count -eq 0) "$($phoneErr.Count) line(s)"

  Section '2. pairing'
  Set-Content $lock 'phone-test' -Encoding ASCII
  New-Item -ItemType File -Force $hook | Out-Null
  # a code stays valid for 10 minutes and allows 3 pairings, and /phone/qr keeps handing out the same valid code, so a code left by an
  # earlier run may already have uses in it: spend those here (the devices are named Test*, the finally revokes them); then /phone/qr gives a fresh code
  $old = (Http "$api/phone/qr?test=1").body | ConvertFrom-Json
  for ($k = 0; $k -lt 4 -and $old.code; $k++) { if ((Http "$api/phone/pair?asphone=1&code=$($old.code)&name=Test%20prep").code -ne 200) { break } }
  $q = (Http "$api/phone/qr?test=1"); $qr = $q.body | ConvertFrom-Json
  Check 'a one-time code and the QR rows come from /phone/qr' ($q.code -eq 200 -and $qr.code -match '^\d{6}$' -and $qr.rows.Count -gt 20 -and $qr.text -like '*/phone/?pair=*') "allowed=$($qr.allowed) lan=$($qr.lan) code=$($qr.code)"
  $wr = Http "$api/phone/pair?asphone=1&code=000000"; $wj = $null; try { $wj = $wr.body | ConvertFrom-Json } catch { }
  Check 'wrong code is refused (403) with code wrong and the label WRONG CODE (W34-C, no sentence)' ($wr.code -eq 403 -and $wj.code -eq 'wrong' -and $wj.label -eq 'WRONG CODE') $wr.body
  $p = Http "$api/phone/pair?asphone=1&code=$($qr.code)&name=Test%20iPhone"; $pj = $null; try { $pj = $p.body | ConvertFrom-Json } catch { }
  Check 'right code pairs: 200 with a token' ($p.code -eq 200 -and $pj.ok -and $pj.token -match '^[0-9a-f]{48}$') "$($p.code) $($p.body)"
  Check 'the token also comes as a cookie, HttpOnly (no page script can read it, W0-2)' ("$($p.headers['Set-Cookie'])" -like 'pt=*' -and "$($p.headers['Set-Cookie'])" -match 'HttpOnly')
  $token = $pj.token
  # Safari and the iPhone Home Screen app keep separate storage: the same code pairs up to 3 devices, then it is spent
  Check 'the same code pairs a 2nd and 3rd time (Home Screen app)' ((Http "$api/phone/pair?asphone=1&code=$($qr.code)&name=Test%20Home").code -eq 200 -and (Http "$api/phone/pair?asphone=1&code=$($qr.code)&name=Test%20Home2").code -eq 200)
  $r4 = Http "$api/phone/pair?asphone=1&code=$($qr.code)"; $j4 = $null; try { $j4 = $r4.body | ConvertFrom-Json } catch { }
  Check 'a 4th pairing with the same code is refused: code expired (W34-C)' ($r4.code -eq 403 -and $j4.code -eq 'expired') $r4.body
  Check 'token as ?t= is NOT accepted any more (it leaked into logs and history, W0-2)' ((Http ("$api/phone/state?asphone=1&" + "t=$token")).code -eq 401)
  $sh = Http "$api/phone/state?asphone=1" @{ 'X-Paddock-Token' = $token }; $sj = $null; try { $sj = $sh.body | ConvertFrom-Json } catch { }
  Check 'token as header works, and the state carries pc {ip, port} (W34-C)' ($sh.code -eq 200 -and $null -ne $sj.pc -and $sj.pc.port -eq 8199)
  Check 'token as cookie works' ((RawStatus '/phone/state?asphone=1' 'localhost:8199' "Cookie: other=1; pt=$token`r`n") -eq 200)
  Check 'a paired phone still never reaches the test hook' ((Http "$api/api/test/frame?asphone=1&IsOnTrack=1" @{ 'X-Paddock-Token' = $token }).code -eq 404)
  Check 'a paired phone gets only the phone app''s routes (W0-2 allow-list: /api/guest/do, /perf/status, /api/watch/open are 404)' ((Http "$api/api/guest/do?asphone=1&c=x" @{ 'X-Paddock-Token' = $token }).code -eq 404 -and (Http "$api/perf/status?asphone=1" @{ 'X-Paddock-Token' = $token }).code -eq 404 -and (Http "$api/api/watch/open?asphone=1" @{ 'X-Paddock-Token' = $token }).code -eq 404)
  $dev = (Http "$api/phone/devices?asphone=1" @{ 'X-Paddock-Token' = $token }).body | ConvertFrom-Json
  $me = $dev.devices | Where-Object { $_.name -eq 'Test iPhone' } | Select-Object -Last 1
  Check 'the phone is listed by name' ($null -ne $me)
  # a second token for the browser part, then revoke the first
  Hook-On; $qr2 = (Http "$api/phone/qr?test=1").body | ConvertFrom-Json
  $p2 = (Http "$api/phone/pair?asphone=1&code=$($qr2.code)&name=Test%20browser").body | ConvertFrom-Json; $token2 = $p2.token
  Check 'a fresh code pairs a second phone' ($token2 -match '^[0-9a-f]{48}$')
  $rv = (Http "$api/phone/revoke?id=$($me.id)&asphone=1" @{ 'X-Paddock-Token' = $token }).body | ConvertFrom-Json
  Check 'revoke removes it' ($rv.removed -eq 1)
  $rr = Http "$api/phone/state?asphone=1" @{ 'X-Paddock-Token' = $token }; $rj = $null; try { $rj = $rr.body | ConvertFrom-Json } catch { }
  Check 'the revoked token is a 401 again, code revoked (FORGOTTEN BY THE PC, W34-C)' ($rr.code -eq 401 -and $rj.code -eq 'revoked') $rr.body
  Check 'the other phone still works' ((Http "$api/phone/state?asphone=1" @{ 'X-Paddock-Token' = $token2 }).code -eq 200)
  # the LAN listeners start on irdash's 30 s pass (phone.cs Sync), so right after a start they are not up yet: once Peter has
  # allowed the LAN, wait up to 75 s for them; still not up then is a FAIL, not a skip
  $lanWanted = Test-Path (Join-Path $root 'dash\phone-allowed.txt'); $lanIp = ''
  $lanUntil = (Get-Date).AddSeconds(75)
  while ($true) {
    $st = (Http "$api/phone/state").body | ConvertFrom-Json   # read only: phone.allowed, phone.lan, phone.ip
    if ($st.phone.lan -and $st.phone.ip) { $lanIp = [string]$st.phone.ip; break }
    if (-not $lanWanted -or (Get-Date) -ge $lanUntil) { break }
    Start-Sleep -Seconds 3
  }
  if ($lanWanted) { Check 'the LAN listens once Peter has allowed it (tools\phone-allow.cmd)' ($lanIp -ne '') "allowed=$($st.phone.allowed) lan=$($st.phone.lan)" }
  if ($lanIp) {
    $lan = "http://$($lanIp):8199"
    Check "the real LAN address ($lanIp) needs a token" ((Http "$lan/phone/state").code -eq 401)
    Check 'the real LAN address works with the token' ((Http "$lan/phone/state" @{ 'X-Paddock-Token' = $token2 }).code -eq 200)
    Check 'the real LAN address never has the test hook' ((Http "$lan/api/test/end" @{ 'X-Paddock-Token' = $token2 }).code -eq 404)
  } else { Write-Output "  note  LAN not allowed (tools\phone-allow.cmd not run): the LAN address itself is not tested" }

  Section '3. the QR code decodes back to the app URL'
  $d = Qr-Decode $qr.rows
  Check "format info valid (BCH), level M, mask $($d.mask)" ($d.bch -and $d.ec -eq 0) "bch=$($d.bch) ec=$($d.ec)"
  Check 'three finder patterns' ($d.finders -eq 3)
  Check "Reed-Solomon check words agree (version $($d.ver))" ($d.rs -eq $true)
  Check 'byte mode, decodes to the exact URL + code' ($d.mode -eq 4 -and $d.text -eq $qr.text) "'$($d.text)' vs '$($qr.text)'"
  Check 'the URL is this PC on port 8199 and the pairing code' ($qr.text -match '^http://[0-9.]+:8199/phone/\?pair=\d{6}$')

  Section '4. /api/do?c=key runs deck keys only (nothing is started here)'
  Check 'an unknown key is refused (400 no)' ((Http "$api/api/do?c=key&a=not-a-key").code -eq 400)
  Check 'a path is refused' ((Http "$api/api/do?c=key&a=..%5Cirdeck").code -eq 400)
  Check 'an empty key is refused' ((Http "$api/api/do?c=key").code -eq 400)
  $map = Get-Content (Join-Path $root 'keys\keys.map') | Where-Object { $_ -match '=' } | ForEach-Object { ($_ -split '=')[0].Trim() }
  $notInMap = @(@('rig-on', 'smart', 'get-out', 'tow', 'fuel-finish', 'say-thanks', 'lock') | Where-Object { $map -notcontains $_ })
  Check 'keys.map has the deck keys the app offers' ($notInMap.Count -eq 0) ($notInMap -join ', ')

  Section '5. the app at iPhone size (393x852)'
  Cdp-Open "$api/phone/"
  $up = Wait-Until "typeof PhoneApp !== 'undefined' && !!PhoneApp.st" 15
  Check 'the app loads and hears from the PC' $up
  $null = Cdp-Eval "PhoneApp.dry = true; PhoneApp.sent = []; true"
  # every command the app can send is one the deck has: a MAIN/MORE key in build-deck.ps1, or a screen command in plugin.html
  $acts = Cdp-Json "PhoneApp.allActions()"
  $missing = @()
  foreach ($a in $acts) {
    if ($a.c -eq 'key') { if ($deck -notmatch [regex]::Escape('"exe": "' + $a.a + '"')) { $missing += "key $($a.a)" } }
    else { if ($plugin -notmatch [regex]::Escape("'$($a.c)'")) { $missing += $a.c } }
  }
  Check "every one of the $($acts.Count) commands is a deck command" ($missing.Count -eq 0) ($missing -join ', ')
  $meta = Cdp-Json "({ vp: document.querySelector('meta[name=viewport]').content, cap: !!document.querySelector('meta[name=apple-mobile-web-app-capable]'), bar: document.querySelector('meta[name=apple-mobile-web-app-status-bar-style]').content, icon: !!document.querySelector('link[rel=apple-touch-icon]'), man: !!document.querySelector('link[rel=manifest]'), dark: document.querySelector('meta[name=color-scheme]').content })"
  Check 'home-screen app: viewport-fit, apple meta, icon, manifest, dark' ($meta.vp -like '*viewport-fit=cover*' -and $meta.cap -and $meta.bar -eq 'black-translucent' -and $meta.icon -and $meta.man -and $meta.dark -eq 'dark')
  $pages = @('home', 'drive', 'sound', 'setup', 'laps', 'clips')
  foreach ($pg in $pages) {
    $null = Cdp-Eval "PhoneApp.show('$pg'); true"
    Start-Sleep -Seconds 3
    $drawn = Wait-Until "document.getElementById('main').children.length > 0" 10
    $t = Cdp-Json $targetsJs
    Check "$pg page: drawn, $($t.n) buttons all >= 48 px" ($drawn -and $t.small.Count -eq 0) ($t.small -join ', ')
    Check "$pg page: no overlapping buttons, no sideways scroll" ($t.overlaps.Count -eq 0 -and -not $t.wide) ($t.overlaps -join '; ')
    $cmds = Cdp-Json "PhoneApp.visibleActions()"
    if ($pg -in @('drive', 'sound', 'setup')) { Check "$pg page: has commands" ($cmds.Count -gt 3) "$($cmds.Count)" }
    Cdp-Shot (Join-Path $shots "phone-$pg.png")
  }
  Check 'no JS errors across the pages' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  # a dry-run press records the exact deck call and sends nothing
  $null = Cdp-Eval "PhoneApp.show('drive'); true"; Start-Sleep -Seconds 2
  $null = Cdp-Eval "PhoneApp.sent = []; document.querySelector('#main [data-c=sndvol][data-a=""sim:+5""]').click(); true"
  Start-Sleep -Milliseconds 300
  $sent = Cdp-Json "PhoneApp.sent"
  Check 'VOL + sends /api/do?c=sndvol&a=sim:+5 (the deck''s live VOL + key, F2)' (@($sent) -contains '/api/do?c=sndvol&a=sim%3A%2B5') ("$sent")
  # the x2 keys, timed inside the page: press, a bounce 300 ms later (ignored), the real second press at 1.2 s (goes through)
  $x2 = Cdp-Eval "(async () => { const sel = '#main [data-c=key][data-a=restart-race]', w = ms => new Promise(r => setTimeout(r, ms)); PhoneApp.sent = []; document.querySelector(sel).click(); const label = document.querySelector(sel + ' b').textContent; await w(300); document.querySelector(sel).click(); const afterBounce = PhoneApp.sent.length; await w(900); document.querySelector(sel).click(); await w(100); return { label, afterBounce, total: PhoneApp.sent.length, urls: PhoneApp.sent }; })()"
  Check 'an x2 key asks AGAIN and ignores a bounce inside 0.75 s' ($x2.label -eq 'AGAIN' -and $x2.afterBounce -eq 1) "'$($x2.label)' sent=$($x2.afterBounce)"
  Check 'the second press within 3 s goes through (the deck''s x2)' ($x2.total -eq 2 -and @($x2.urls | Where-Object { $_ -ne '/api/do?c=key&a=restart-race' }).Count -eq 0) "total=$($x2.total)"
  $null = Cdp-Eval "PhoneApp.show('setup'); true"
  $mdo = Wait-Until "PhoneApp.sent.indexOf('/api/do?c=mdopen') >= 0" 5
  Check 'SETUP tells the top screen (mdopen) like the deck' $mdo ("sent=" + (Cdp-Eval "JSON.stringify(PhoneApp.sent)") + " page=" + (Cdp-Eval "PhoneApp.page"))
  $null = Cdp-Eval "PhoneApp.show('sound'); true"; Start-Sleep -Seconds 3
  $sndN = Cdp-Json "PhoneApp.visibleActions().filter(a => a.c === 'sndvol').length"
  Check 'SOUND shows the levels with up / down' ($sndN -ge 4) "$sndN"
  # the pair screen: the app loaded "as a phone" with no token gets a 401 and asks to pair
  Cdp-Close
  Cdp-Open "$api/phone/?asphone=1"
  $pairShown = Wait-Until "!!document.getElementById('pairCode')" 15
  Check 'a phone without a token sees the pair screen' $pairShown
  $t = Cdp-Json $targetsJs
  Check 'pair screen: targets >= 48 px, no overlaps' ($t.small.Count -eq 0 -and $t.overlaps.Count -eq 0) ($t.small -join ', ')
  Cdp-Shot (Join-Path $shots 'phone-pair.png')
  $null = Cdp-Eval "document.getElementById('pairCode').value = '000000'; document.querySelector('[data-pair-go]').click(); true"
  $err = Wait-Until "!!document.querySelector('.pair .err')" 8
  Check 'a wrong code says so, plainly' $err
  Hook-On; $qr3 = (Http "$api/phone/qr?test=1").body | ConvertFrom-Json
  $null = Cdp-Eval "document.getElementById('pairCode').value = '$($qr3.code)'; document.querySelector('[data-pair-go]').click(); true"
  $paired = Wait-Until "PhoneApp.paired === true && !!PhoneApp.st" 12
  Check 'the right code pairs from the app and it comes alive' $paired
  $devId3 = Cdp-Eval "PhoneApp.devId || ''"
  $stateOk = Cdp-Eval "fetch('/phone/state', { credentials: 'same-origin' }).then(r => r.status)"
  Check 'the saved address carries no token (it lives in an HttpOnly cookie since W0-2) and /phone/state answers 200 after pairing' (((Cdp-Eval "location.search.indexOf('t=') < 0") -eq $true) -and $stateOk -eq 200) "stateOk=$stateOk"
  Check 'no JS errors on the pair screen' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')

  Section '6. driving mode (pretend session): only what the deck allows'
  $null = Cdp-Eval "PhoneApp.dry = true; PhoneApp.sent = []; true"
  Hook-On
  $r = Invoke-WebRequest -UseBasicParsing "$api/api/test/frame?IsOnTrack=1&Speed=42&SessionNum=0&Lap=2&SessionTime=120&FuelLevel=30" -TimeoutSec 20
  $drv = Wait-Until "PhoneApp.st && PhoneApp.st.onTrack === true" 12
  Check 'the app sees him in the car' $drv
  $null = Cdp-Eval "PhoneApp.show('home'); true"; Start-Sleep -Seconds 2
  $big = Cdp-Json "({ a: document.querySelector('.big').dataset.a, pit: !!document.querySelector('#main [data-a=fuel-finish]') })"
  Check 'HOME in the car: the big button is RESET CAR, the pit row is there' ($big.a -eq 'tow' -and $big.pit) "$($big.a)"
  Cdp-Shot (Join-Path $shots 'phone-driving.png')
  $null = Cdp-Eval "PhoneApp.show('drive'); true"; Start-Sleep -Seconds 3
  $vis = Cdp-Json "PhoneApp.visibleActions()"
  $gone = @('rig-on', 'smart', 'showcase', 'sleep', 'lock') | Where-Object { $n = $_; @($vis | Where-Object { $_.c -eq 'key' -and $_.a -eq $n }).Count -gt 0 }
  Check 'START and PC keys are gone while driving' ($gone.Count -eq 0) ($gone -join ', ')
  Check 'pit, chat and volume keys stay' (@($vis | Where-Object { ($_.c -eq 'key' -and $_.a -in @('fuel-finish', 'say-thanks', 'get-out', 'tow')) -or ($_.c -eq 'sndvol' -and $_.a -eq 'sim:+5') }).Count -eq 5)
  $null = Cdp-Eval "PhoneApp.setSeg('drive', 'replay'); true"; Start-Sleep -Seconds 2
  $vis = Cdp-Json "PhoneApp.visibleActions()"
  $rp = @($vis | Where-Object { $_.c -like 'rp*' })
  Check 'replay keys are dim and disabled while driving' ($rp.Count -gt 0 -and @($rp | Where-Object { -not $_.disabled }).Count -eq 0) "$($rp.Count) keys"
  Check 'the server refuses RIG ON while driving (400)' ((Http "$api/api/do?c=key&a=rig-on").code -eq 400)
  Check 'the server refuses LAST DRIVE while driving (400)' ((Http "$api/api/do?c=key&a=test-drive-last").code -eq 400)
  $null = Invoke-WebRequest -UseBasicParsing "$api/api/test/end" -TimeoutSec 20
  $backOk = Wait-Until "PhoneApp.st && PhoneApp.st.onTrack === false" 12
  Check 'back out of the car, the app follows' $backOk
  Check 'no JS errors in driving mode' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close
  }   # end of sections 1-6 (they need the rig; -LayoutOnly skips them)

  Section '7. layout: every screen on iPhone SE, 14, 15, Pro Max (portrait) and 15 landscape, with the notch and home-indicator insets'
  $layoutJs = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'phone-layout.js'), [Text.Encoding]::UTF8)
  # the copy rules (docs\COPY-RULES.md), the same table tests\copy-audit-test.ps1 uses
  $emoji = '[☀-☄☇-➿⭐⭕]|[\uD83C-\uD83E][\uDC00-\uDFFF]'
  $banned = [ordered]@{
    'addresses him'      = "(?i)\byou(?:r|rs|rself|'re|'ve|'ll|’re|’ve|’ll)?\b"
    'greeting'           = '(?i)\bgood (?:morning|afternoon|evening|night)\b|\bwelcome\b|\bready when\b|\bwhen you\b|\bhello\b'
    'filler word'        = '(?i)\b(?:just|simply|quietly|let''s|here''s|insights?|journey|stories|story|by itself|by themselves|automatically)\b'
    'exclamation'        = '[A-Za-z0-9\)\]]!(?:\s|$|["''<])'
    'dash aside'         = '—|[A-Za-z0-9\.\)] – [A-Za-z]|[a-z]{3,} - [A-Za-z]{3,}'
    'emoji'              = $emoji
    'how it is computed' = '(?i)outline from|from your own|sampled \d|explains \d|is the mean|mean over|worked out from|last time here|first time here|as of last'
    'hint or caption'    = '(?i)\b(?:tap to|press to|tip:|hint:|reading the|looking for|one moment|please)\b'
  }
  function Banned-Hits([string]$t) { $h = @(); foreach ($k in $banned.Keys) { if ([regex]::IsMatch($t, $banned[$k])) { $h += $k } }; return $h }
  # what each control must say for what it sends (the deck's own words); read from the page's own labels
  # F2: the deck's own words (docs\GLOSSARY.md), the same as the keys say: HOME, DRIVE, SAVE SPOT, QUIT TO MENU, FAST REPAIR, CLEAR PIT, LOCK
  $keyWords = @{ 'rig-on' = '^home$'; 'smart' = '^drive$'; 'get-out' = '^get out$'; 'tow' = '^reset car$'; 'spot-save' = '^save spot$'; 'spot-back' = '^back to spot$';
    'restart-race' = '^restart$'; 'skip-session' = '^skip$'; 'quit-main' = '^quit to menu$'; 'fuel-finish' = '^fuel to finish$'; 'pit-tires' = '^tires$'; 'pit-clear' = '^clear pit$'; 'pit-fr' = '^fast repair$';
    'say-thanks' = '^thanks$'; 'lock' = '^lock$' }
  $lt = [regex]::Unescape('‹'); $gt = [regex]::Unescape('›'); $minus = [regex]::Unescape('−')
  $cmdWords = @{ rpplay = '^play / pause$'; rpback10 = '^back 10 s$'; rprew = '^rewind$'; rpfast = '^fast$'; rpslow = '^slow mo$'; rplive = '^live$'; rplapprev = '^◀ lap$'; rplapnext = '^lap ▶$'; rpincprev = "^incident ${lt}$"; rpincnext = "^incident ${gt}$";
    rpmyinc = '^my last incident$'; rpphoto = '^photo$'; rpmycar = '^my car$'; rpahead = '^car ahead$'; rpbehind = '^car behind$'; rpleader = '^leader$'; rpcamnext = '^next camera$'; rphideui = '^hide ui$';
    deltaon = '^delta bar$'; deltaref = '^vs$'; sndmute = '^mute$'; mdstart = '^start$'; mdcancel = '^cancel$'; mdgetout = '^get out$'; mdtow = '^reset car$'; mddamage = '^damage$'; mdstar = '^favourite$'; mdclear = '^clear$'; mdfindlayout = '^layout$' }
  $sizes = @(
    @{ n = '375x667'; w = 375; h = 667; top = 20; bottom = 0; left = 0; right = 0; end = $true },        # iPhone SE: status bar only, no home indicator
    @{ n = '390x844'; w = 390; h = 844; top = 47; bottom = 34; left = 0; right = 0; end = $false },      # iPhone 14: notch
    @{ n = '393x852'; w = 393; h = 852; top = 59; bottom = 34; left = 0; right = 0; end = $false },      # iPhone 15: Dynamic Island
    @{ n = '430x932'; w = 430; h = 932; top = 59; bottom = 34; left = 0; right = 0; end = $false },      # Pro Max
    @{ n = '852x393'; w = 852; h = 393; top = 0; bottom = 21; left = 59; right = 59; end = $true }       # iPhone 15 landscape
  )
  $screens = @('home-idle', 'home-off', 'home-lost', 'home-session', 'home-driving', 'drive-keys', 'drive-replay', 'drive-replay-driving', 'drive-overlays', 'sound', 'setup', 'setup-driving', 'laps-sessions', 'laps-detail', 'laps-debrief', 'laps-videos', 'clip', 'clip-done', 'pair')
  if ($Size.Count) { $sizes = @($sizes | Where-Object { $Size -contains $_.n }) }; if ($Screen.Count) { $screens = @($screens | Where-Object { $Screen -contains $_ }) }
  $errCount = @{}; $nStates = 0; $scrolled = 0; $minLast = 999; $bannedHits = @(); $jsErr = @(); $ctlBad = @(); $ctlN = 0; $ctlScreens = 0; $insetMode = @{}; $shotFiles = @{}; $allTexts = @()
  foreach ($sz in $sizes) {
    Assert-RigFreeIf
    # the app as a phone with no token (?asphone=1): every request is answered by the fixture, nothing is read from the PC
    Cdp-Open "$api/phone/index.html?asphone=1" $sz.w $sz.h (10900 + (Get-Random -Maximum 90))
    $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
    $null = Cdp 'Emulation.setSafeAreaInsetsOverride' @{ insets = @{ top = $sz.top; bottom = $sz.bottom; left = $sz.left; right = $sz.right } }
    $probe = Cdp-Eval "(() => { const d = document.createElement('div'); d.style.cssText = 'position:fixed;top:0;left:0;padding:env(safe-area-inset-top,0px) 0 env(safe-area-inset-bottom,0px) env(safe-area-inset-left,0px)'; document.body.appendChild(d); const c = getComputedStyle(d); const v = c.paddingTop + '/' + c.paddingBottom + '/' + c.paddingLeft; d.remove(); return v; })()"
    $want = "$($sz.top)px/$($sz.bottom)px/$($sz.left)px"
    if ($probe -eq $want) { $insetMode[$sz.n] = 'env()' }
    else {   # the browser did not take the override: set the custom properties the app reads
      $null = Cdp-Eval "(() => { const s = document.documentElement.style; s.setProperty('--sat', '$($sz.top)px'); s.setProperty('--sab', '$($sz.bottom)px'); s.setProperty('--sal', '$($sz.left)px'); s.setProperty('--sar', '$($sz.right)px'); return true; })()"
      $insetMode[$sz.n] = 'css variables'
    }
    $null = Cdp-Eval $layoutJs
    $ok7 = Cdp-Eval "typeof window.__setScreen === 'function'"
    if ($ok7 -ne $true) { Check "$($sz.n): the layout helpers load" $false "$ok7"; Cdp-Close; continue }
    foreach ($sc in $screens) {
      $null = Cdp-Eval "window.__setScreen('$sc').then(() => true)"
      $r = Cdp-JsonAsync "window.__check()"
      $nStates++
      if ($r.scrollable) { $scrolled++ }
      if ($r.lastGap -lt $minLast -and -not $r.pairing) { $minLast = $r.lastGap }
      foreach ($e in @($r.errs)) { $k = ($e -split ':')[0]; if (-not $errCount.ContainsKey($k)) { $errCount[$k] = New-Object System.Collections.Generic.List[string] }; $errCount[$k].Add("$($sz.n) $sc $e") }
      Check "$($sz.n) $sc`: $($r.vw)x$($r.vh), $($r.controls) controls, insets $($r.sat)/$($r.sab)/$($r.sal)/$($r.sar), $(if ($r.scrollable) { "scrolls $($r.scrollMax) px, last item $($r.lastGap) px above the bar" } else { 'fits without scrolling' })" (@($r.errs).Count -eq 0) ((@($r.errs) | Select-Object -First 4) -join ' | ')
      foreach ($t in @($r.texts)) { $h = Banned-Hits ([string]$t); if ($h.Count) { $bannedHits += "$($sz.n) $sc '$t' <- $($h -join ', ')" } }
      if ($sz.n -eq '390x844') { $allTexts += @($r.texts | ForEach-Object { "$sc|$_" }) }   # F2 (7d): every number as drawn
      $f = Join-Path $shots "phone2-$sc-$($sz.n).png"; Cdp-Shot $f; $shotFiles["$sc|$($sz.n)"] = $f
      if ($sz.end) { $null = Cdp-Eval "window.__scrollEnd().then(() => true)"; Cdp-Shot (Join-Path $shots "phone2-$sc-$($sz.n)-end.png"); $null = Cdp-Eval "window.__scrollTop().then(() => true)" }
      # every control, once, on the 390 x 844 phone: it sends the exact deck call and says what it does
      if ($sz.n -eq '390x844' -and $sc -ne 'pair') {
        $ctl = @((Cdp-JsonAsync "window.__controls()") | ForEach-Object { $_ } | Where-Object { $_ })
        $ctlScreens++
        foreach ($c in $ctl) {
          $ctlN++
          if (-not $c.ok) { $ctlBad += "$sc $($c.c)/$($c.a): sent '$($c.got)'"; continue }
          $want = $null
          if ($c.c -eq 'key') { $want = $keyWords[$c.a]; if (-not $want) { $ctlBad += "$sc unknown key $($c.a)" } }
          elseif ($c.c -eq 'ovpreset' -or $c.c -eq 'sndpreset') { $want = '^' + [regex]::Escape($c.a) + '$' }
          elseif ($c.c -eq 'sndvol' -and $c.a -like 'sim:?5') { $want = if ($c.a -like '*-5') { '^vol ' + $minus + '$' } else { '^vol \+$' } }   # the deck's live VOL keys (F2)
          elseif ($c.c -eq 'sndvol') { $want = if ($c.a -like '*:-10') { '^' + $minus + '$' } else { '^\+$' } }
          elseif ($c.c -eq 'sndmute' -and $c.a -eq 'spotter' -and $sc -like 'drive-*') { $want = '^spotter$' }                                   # the deck's live SPOTTER key
          elseif ($cmdWords.ContainsKey($c.c)) { $want = $cmdWords[$c.c] }
          if ($want -and $c.label -notmatch $want) { $ctlBad += "$sc $($c.c)/$($c.a): the button says '$($c.label)'" }
          if ($c.x2 -and $c.after -ne 'AGAIN') { $ctlBad += "$sc $($c.a): a x2 key did not ask again" }
        }
      }
    }
    $jsErr += @($script:cdp.errors | ForEach-Object { "$($sz.n): $_" })
    Cdp-Close
  }
  Write-Output ''
  Write-Output "  summary over $nStates screen states ($($sizes.Count) sizes x $($screens.Count) screens); safe-area insets by $((($insetMode.GetEnumerator() | ForEach-Object { "$($_.Key) $($_.Value)" }) -join ', '))"
  foreach ($k in @('page scrolls sideways', 'page scrolls down', 'scroll area scrolls sideways', 'strip not at the top', 'tab bar not at the bottom', 'scroll area under the strip', 'scroll area under the dock / tab bar', 'dock under the tab bar', 'hidden dock still takes space', 'empty dock',
      'strip padding is less than the top inset', 'tab under the home indicator', 'tab outside the side insets', 'more than 5 tabs', 'first element above the scroll area', 'last element under the bar', 'last element cut off',
      'text off the screen', 'text inside the notch side', 'text clipped by its box', 'text wider than its box', 'word split across lines', 'text overlaps text', 'text under 16 px', 'control under 48 px', 'control off the screen', 'controls overlap', 'box wider than the screen', 'box outside its parent')) {
    $n = if ($errCount.ContainsKey($k)) { $errCount[$k].Count } else { 0 }
    Check "never: $k" ($n -eq 0) (($errCount[$k] | Select-Object -First 3) -join ' | ')
  }
  Check "the end-of-scroll test ran on real scrolling ($scrolled of $nStates states scroll; the smallest gap above the bar is $minLast px)" ($scrolled -gt ($nStates / 3) -and $minLast -ge 0)
  Check 'no JS errors on any screen at any size' ($jsErr.Count -eq 0) ($jsErr -join ' | ')
  Check "no banned word on any screen (docs\COPY-RULES.md; $nStates states)" ($bannedHits.Count -eq 0) (($bannedHits | Select-Object -First 8) -join ' | ')
  Check "every one of $ctlN controls on $ctlScreens screens sends the exact deck call and says what it does" ($ctlBad.Count -eq 0 -and $ctlN -gt 100) "$(($ctlBad | Select-Object -First 8) -join ' | ') ($ctlN pressed)"
  # the CSS rules that make it iOS-proof: all four safe-area insets, dynamic viewport units (no plain 100vh), no page-level elastic scroll, one scroll area
  $css = [IO.File]::ReadAllText((Join-Path $root 'dash\www\phone\app.css'))
  $scrollers = @([regex]::Matches($css, '(?m)^([^{}\n]+)\{[^}]*overflow-y:\s*(?:auto|scroll)') | ForEach-Object { $_.Groups[1].Value.Trim() })
  $iosMiss = @(@('safe-area-inset-top', 'safe-area-inset-bottom', 'safe-area-inset-left', 'safe-area-inset-right', '100dvh', 'overscroll-behavior', '-webkit-overflow-scrolling: touch', 'position: fixed; inset: 0') | Where-Object { $css.IndexOf($_) -lt 0 })
  Check "CSS: all four safe-area insets, 100dvh, overscroll-behavior, touch scrolling, a fixed shell; no 100vh; ONE scroll area ($($scrollers -join ', '))" ($iosMiss.Count -eq 0 -and $css -notmatch '100vh' -and $scrollers.Count -eq 1 -and $scrollers[0] -eq '#scroll') ("missing: $($iosMiss -join ', ') scrollers: $($scrollers -join ', ')")
  # every string in the app's own files against the same words (the states that are not on screen right now)
  $srcBad = @(); $nStr = 0
  $strRx = New-Object Text.RegularExpressions.Regex("'((?:[^'\\\r\n]|\\.)*)'|""((?:[^""\\\r\n]|\\.)*)""", 'Singleline')
  foreach ($fn in 'app.js', 'index.html') {
    $txt = [IO.File]::ReadAllText((Join-Path $root "dash\www\phone\$fn")).Replace("`r`n", "`n")
    $txt = [regex]::Replace($txt, '(?s)/\*.*?\*/', { param($m) $m.Value -replace '[^\n]', ' ' }); $txt = [regex]::Replace($txt, '(?s)<!--.*?-->', ' ')
    $txt = [regex]::Replace($txt, '(?m)^\s*//.*$', ''); $txt = [regex]::Replace($txt, '(?<=\s)//\s.*$', '', 'Multiline')
    foreach ($m in $strRx.Matches($txt)) { $s = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }; if ($s.Length -lt 4 -or $s -notmatch '[A-Za-z]{3}') { continue }; $s = [regex]::Replace($s, '<[^>]*>', ' '); $nStr++; $h = Banned-Hits $s; if ($h.Count) { $srcBad += "$fn '$($s.Trim())' <- $($h -join ', ')" } }
  }
  Check "no banned word in the $nStr strings of app.js and index.html" ($srcBad.Count -eq 0) (($srcBad | Select-Object -First 6) -join ' | ')

  # ---- F2 (2026-12-03, findings-next I11): the phone to the standard. Static files only, so it runs with -LayoutOnly while Peter races. ----
  Section '7d. F2: one palette, one formatter, the phone''s own size scale (16 px floor), the deck''s words'
  $phDir = Join-Path $root 'dash\www\phone'
  $cssF = [IO.File]::ReadAllText((Join-Path $phDir 'app.css'), [Text.Encoding]::UTF8); $jsF = [IO.File]::ReadAllText((Join-Path $phDir 'app.js'), [Text.Encoding]::UTF8); $htmlF = [IO.File]::ReadAllText((Join-Path $phDir 'index.html'), [Text.Encoding]::UTF8)
  $cssBare = [regex]::Replace($cssF, '(?s)/\*.*?\*/', '')
  $iDesign = $htmlF.IndexOf('../app/design.css'); $iCss = $htmlF.IndexOf('href="app.css'); $iFmt = $htmlF.IndexOf('../app/lib/format.js'); $iJs = $htmlF.IndexOf('src="app.js')
  Check 'index.html loads ../app/design.css before app.css and ../app/lib/format.js before app.js' ($iDesign -ge 0 -and $iCss -gt $iDesign -and $iFmt -ge 0 -and $iJs -gt $iFmt)
  $lit = @([regex]::Matches(([regex]::Replace($cssBare, 'url\("data:[^"]*"\)', '')), '#[0-9A-Fa-f]{3,8}\b|\brgba?\(|\bhsla?\(') | ForEach-Object { $_.Value })
  Check "app.css writes no colour of its own: every colour is a design.css token ($($lit.Count) literals)" ($lit.Count -eq 0) ($lit -join ' ')
  $ownPal = @([regex]::Matches($cssBare, '--(panel2|line2|mute|dim|gold2|green|red|purple|amber|ink|bg|panel|line|gold)\s*:') | ForEach-Object { $_.Value })
  Check 'app.css defines no palette token (design.css owns --bg, --ink, --gold ...; the old second gold --gold2 is gone)' ($ownPal.Count -eq 0) ($ownPal -join ' ')
  Check 'no gradient in app.css (the big button, SAVE and PAIR are flat gold)' ($cssBare -notmatch 'gradient\(')
  $scale = @([regex]::Matches($cssBare, '--p-[a-z]+:\s*(\d+)px') | ForEach-Object { [int]$_.Groups[1].Value })
  Check "the phone's own size scale ($($scale -join ' / ') px) starts at 16 px" ($scale.Count -ge 5 -and ($scale | Measure-Object -Minimum).Minimum -ge 16)
  $fsBad = @([regex]::Matches($cssBare, 'font-size:\s*([^;}]+)') | ForEach-Object { $_.Groups[1].Value.Trim() } | Where-Object { $_ -notmatch '^var\(--p-[a-z]+\)$' -and -not ($_ -match '^(\d+(?:\.\d+)?)px$' -and [double]$Matches[1] -ge 16) })
  $fShort = @([regex]::Matches($cssBare, '(?<![-\w])font:\s*([^;}]+)') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -notmatch 'var\(--p-[a-z]+\)' })
  Check 'every font size in app.css is one of the scale''s tokens (or 16 px and up)' ($fsBad.Count -eq 0 -and $fShort.Count -eq 0) (($fsBad + $fShort) -join ' | ')
  $hand = @('\.toFixed\(', 'toLocale(?:Date|Time)?String', "' s'", '1048576', 'padStart', "timeZone:" | Where-Object { $jsF -match $_ })
  Check 'app.js formats no number by hand (no toFixed, toLocale*, " s" units, MB maths, own clock)' ($hand.Count -eq 0) ($hand -join ', ')
  $notFmt = @(@('lap', 'gap', 'time', 'dur', 'size', 'inc', 'whenShort', 'sessionName', 'trackShort', 'carShort') | Where-Object { $jsF -notmatch ("this\.fmt\('" + $_ + "'") })
  Check 'app.js''s number helpers are Fmt''s: lap, gap, time, dur, size, inc, whenShort (P5), sessionName, trackShort, carShort, result' ($notFmt.Count -eq 0 -and $jsF -match 'F\.result\(r\)') ($notFmt -join ', ')
  # every number as drawn on the 390 x 844 screens: no unit " s" after a number (the replay key's Back 10 S is the deck's key word, W17-B), no two-decimal time, no raw seconds
  $numBad = @($allTexts | Where-Object { $t = ($_ -split '\|', 2)[1]; ($t -match '\d s\b' -and $t -notmatch '^Back 10 S$') -or $t -match '(?<![\d:])\d+\.\d\d(?!\d)' -or $t -match '(?<![:\d+−])\d{2,3}\.\d{3}\b' })
  Check "every number on the phone is Fmt's form: m:ss.mmm laps, signed thousandths, no "" s"" ($($allTexts.Count) texts on the 390 x 844 screens)" ($allTexts.Count -gt 100 -and $numBad.Count -eq 0) (($numBad | Select-Object -First 6) -join ' | ')
  # the deck's words: every key the phone shows is a canonical name in docs\GLOSSARY.md (the key's word wins)
  $gloss = @([regex]::Matches([IO.File]::ReadAllText((Join-Path $root 'docs\GLOSSARY.md'), [Text.Encoding]::UTF8), '(?m)^\| \*\*([^*]+)\*\* \|') | ForEach-Object { $_.Groups[1].Value })
  $phKeys = @([regex]::Matches($jsF, "\['(?:car|ses|pit|talk|pc)', '[a-z0-9-]+', '([A-Z][^']*)'") | ForEach-Object { $_.Groups[1].Value }) + @([regex]::Matches($jsF, "\['snd(?:vol|mute)', '[a-z0-9:+-]+', '([^']+)'\]") | ForEach-Object { $_.Groups[1].Value })
  $notGloss = @($phKeys | Where-Object { $gloss -notcontains $_ })
  Check "every phone key says the deck's word ($($phKeys.Count) keys: $($phKeys -join ', '))" ($phKeys.Count -ge 17 -and $notGloss.Count -eq 0) ($notGloss -join ', ')
  Check 'the old phone words are gone (Get in, Rig on, Mark spot, Lock PC, Repair, Game +, Mute PC, Good race)' ($jsF -notmatch "'(Get in|Rig on|Mark spot|Lock PC|Repair|Clear|Quit|Fuel|Game [+−]|Mute PC|Good race|Sorry)'")
  Check 'no Tires black-box key (Peter had the tyre panel removed) and no phone-only key but LOCK' ($jsF -cnotmatch "'bb-f\d+'|'pit-ws'|'seat-(?:up|down)'|'say-(?:sorry|gg)'|'mute'|'showcase'|'vol-(?:up|down)'")
  $lay = [IO.File]::ReadAllText((Join-Path $root 'deck\layout.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
  Check "deck\layout.json's phone-only exes are LOCK, OFFICIAL, PIT-FR and PIT-TIRES (W30-C part 2: TIRES and FAST REPAIR are add-on keys, their exes stay for the phone and for irdash's c=key) (D6: OFFICIAL's key is the add-on's; D7: LOCK's QUIT-page key is a plugin confirm) ($((@($lay.phoneOnly) | ForEach-Object { $_.exe }) -join ', '))" ((@($lay.phoneOnly | ForEach-Object { $_.exe } | Sort-Object) -join ',') -eq 'lock,official,pit-fr,pit-tires')
  $phCs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\phone.cs')); $rsCs = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigstate.cs'))
  Check 'irdash lets a phone fetch the two shared files and nothing else under /app (phone.cs Open before pairing, rigstate.cs route list after)' ($phCs -match 'SharedFiles = \{ "/app/design\.css", "/app/lib/format\.js" \}' -and $phCs -match 'Array\.IndexOf\(SharedFiles, path\) >= 0' -and $rsCs -match '"/app/design\.css", "/app/lib/format\.js" \}' -and ([regex]::Matches($rsCs + $phCs, '"/app/[^"]*"')).Count -eq 4)
  Check 'the in-session list follows the keys: no volume exe, no black box (sndvol / sndmute stay allowed)' ($rsCs -notmatch '"vol-up"|"bb-f\d+"|"pit-ws"|"say-gg"' -and $rsCs -match 'PhoneSessionCmds = new HashSet<string> \{ "sndmute", "sndvol"')

  Section '7b. behaviour: going in and out of pages, what a redraw leaves alone (393x852)'
  Assert-RigFreeIf
  Cdp-Open "$api/phone/index.html?asphone=1" 393 852 (10900 + (Get-Random -Maximum 90))
  $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
  $null = Cdp 'Emulation.setSafeAreaInsetsOverride' @{ insets = @{ top = 59; bottom = 34; left = 0; right = 0 } }
  $null = Cdp-Eval $layoutJs
  $fl = Cdp-JsonAsync "window.__flows()"
  $flowNames = [ordered]@{
    detailOpens = 'a session opens with a Back button and one history step'; detailTop = 'it opens at the top'; backList = 'Back returns to the list at the same scroll position'; swipeBack = 'the iPhone swipe-back closes it instead of leaving the app';
    tabAgain = 'the Laps tab pressed again returns to the list'; lastRow = 'HOME offers the last session'; lastOpens = 'it opens in Laps with Back = Home'; lastBack = 'Back returns to HOME';
    forgetArms = 'Forget asks first (Again?)'; forgetDoes = 'the second press forgets the phone'; searchKept = 'a redraw keeps the search box, its text and focus'; searchLocal = 'typing filters on the phone and sends nothing'; searchPicks = 'a tap on a result picks that drive';
    noRepaint = 'an unchanged poll replaces nothing'; fingerHolds = 'a changed poll waits while a finger is down, then draws'; scrollKept = 'the scroll position survives a redraw';
    driveSegs = 'DRIVE has Keys, Replay, Overlays'; replayShown = 'Replay shows its 18 keys'; overlaysShown = 'Overlays shows presets and widgets'; replayDim = 'Replay is dim and disabled while driving'; drivingKeys = 'START and PC keys are gone while driving';
    toastFits = 'a message shows inside the screen above the dock'; toastBad = 'an error message is red';
    shareAsks = 'MAKE SHARE VIDEO asks the PC and shows progress'; tabs = 'five tabs, each opens its page, one marked'; x2Arms = 'an x2 key arms: Again? and one call'; x2Disarms = 'it disarms after 3 s'
  }
  foreach ($k in $flowNames.Keys) { Check $flowNames[$k] ($fl.$k -eq $true) "got '$($fl.$k)'" }
  Check 'no JS errors in these flows' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close

  Section '7c. pictures'
  Add-Type -AssemblyName System.Drawing
  function Make-Sheet($tag, $outName, $cols, $cw) {
    $files = @($screens | ForEach-Object { $shotFiles["$_|$tag"] } | Where-Object { $_ -and (Test-Path $_) })
    if (-not $files.Count) { return $null }
    $first = [Drawing.Image]::FromFile($files[0]); $ch = [int]($cw * $first.Height / $first.Width); $first.Dispose()
    $lab = 22; $rows = [math]::Ceiling($files.Count / $cols)
    $bmp = New-Object Drawing.Bitmap ($cols * ($cw + 8) + 8), ($rows * ($ch + $lab + 8) + 8)
    $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(8, 8, 10)); $g.InterpolationMode = 'HighQualityBicubic'
    $font = New-Object Drawing.Font 'Segoe UI', 10; $br = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(212, 175, 55)); $i = 0
    foreach ($f in $files) {
      $img = [Drawing.Image]::FromFile($f); $x = 8 + ($i % $cols) * ($cw + 8); $y = 8 + [math]::Floor($i / $cols) * ($ch + $lab + 8)
      $g.DrawString(([IO.Path]::GetFileNameWithoutExtension($f) -replace '^phone2-', ''), $font, $br, $x, $y); $g.DrawImage($img, $x, $y + $lab, $cw, $ch); $img.Dispose(); $i++
    }
    $g.Dispose(); $out = Join-Path $shots $outName; $bmp.Save($out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose(); return $out
  }
  $s1 = Make-Sheet '390x844' 'phone2-sheet.png' 6 240
  Check 'contact sheet phone2-sheet.png (390x844, every screen)' ($s1 -and (Test-Path $s1))
  $null = Make-Sheet '375x667' 'phone2-sheet-se.png' 6 240
  $null = Make-Sheet '852x393' 'phone2-sheet-landscape.png' 4 400
  $null = Make-Sheet '430x932' 'phone2-sheet-promax.png' 6 240
  Check "$($shotFiles.Count) pictures written (tests\shots\phone2-<screen>-<size>.png)" ($shotFiles.Count -eq $screens.Count * $sizes.Count)

  Section '7e. W34-A: the lap strip, the pairing labels, the tab width, the search with the keyboard up, the bare levels, the HOME words'
  Assert-RigFreeIf
  $dot = [string][char]0xB7
  Cdp-Open "$api/phone/index.html?asphone=1" 375 667 (10900 + (Get-Random -Maximum 90))
  $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
  $null = Cdp 'Emulation.setSafeAreaInsetsOverride' @{ insets = @{ top = 20; bottom = 0; left = 0; right = 0 } }
  $null = Cdp-Eval $layoutJs
  # (1) POSITION BY LAP: one strip, a bar per lap, P1 the tallest, START and FINISH at the ends, LED FROM under it; 20 and 40 laps
  $null = Cdp-Eval @'
window.__strip = async (n, holes) => {
  const A = PhoneApp, pos = [];
  for (let i = 1; i <= n; i++) pos.push({ lap: i, position: (holes || []).indexOf(i) >= 0 ? 0 : i <= 4 ? 6 - i : i > n - 5 ? 2 : (i % 7 === 0 ? 2 : 1) });
  A.db.data.positionByLap = pos; A.skelName = ''; A.render(); await new Promise(r => setTimeout(r, 200));
  const b = document.querySelector('.bars.strip'), br = b.getBoundingClientRect(), bars = Array.from(b.children), hs = x => x.getBoundingClientRect().height;
  const p1 = bars.filter(x => x.classList.contains('p1')), rest = bars.filter(x => !x.classList.contains('p1')), sc = document.getElementById('scroll');
  return { bars: bars.length, inside: bars.every(x => { const r = x.getBoundingClientRect(); return r.width >= 1 && r.left >= br.left - 0.5 && r.right <= br.right + 0.5; }),
    tallest: p1.length > 0 && rest.length > 0 && Math.min.apply(null, p1.map(hs)) > Math.max.apply(null, rest.map(hs)),
    first: bars[0].getBoundingClientRect().left - br.left, minW: Math.min.apply(null, bars.map(x => x.getBoundingClientRect().width)), ends: document.querySelector('.ends').innerText.replace(/\s+/g, ' '),
    led: (document.querySelector('.led') || {}).textContent || '', rows: Array.from(document.querySelectorAll('#main .row.static')).filter(x => /^LAP \d/i.test(x.textContent.trim())).length,
    wide: sc.scrollWidth > sc.clientWidth || document.documentElement.scrollWidth > window.innerWidth, h: b.closest('.card').getBoundingClientRect().height, expLed: (pos.filter(x => x.position === 1)[0] || {}).lap,
    dim: bars.filter(x => x.classList.contains('nopos')).map(x => bars.indexOf(x) + 1), dimOp: bars.filter(x => x.classList.contains('nopos')).map(x => +getComputedStyle(x).opacity),
    maxW: Math.max.apply(null, bars.map(x => x.getBoundingClientRect().width)), gap: getComputedStyle(b).columnGap };
};
// W35-B: a failed debrief load tries once more 5 s after its minute is up, then says Not ready
window.__dbRetry = async () => {
  const A = PhoneApp, realJson = A.json, sleep = ms => new Promise(r => setTimeout(r, ms)); let calls = 0;
  A.json = async u => { if (u === '/sessions') calls++; throw new Error('offline'); };
  const d = { loading: true }; A.db = d; A.sessions = null; A.dbWaitUntil = 0;
  try {
    A.loadDebrief(); await sleep(400); const c1 = calls, f1 = !!d.failed;
    await sleep(5400); return { c1: c1, f1: f1, c2: calls, f2: !!d.failed };
  } finally { A.json = realJson; A.db = null; }
};
// W36-A: leaving the page clears the debrief's retry timer: no fetch after the page changed
window.__dbLeave = async () => {
  const A = PhoneApp, realJson = A.json, sleep = ms => new Promise(r => setTimeout(r, ms)); let calls = 0;
  A.json = async u => { throw new Error('offline'); };
  const realLoad = A.loadDebrief; A.loadDebrief = function () { calls++; return realLoad.apply(this, arguments); };      // count the debrief's own loads (other pages fetch /sessions too)
  const d = { loading: true }; A.db = d; A.sessions = null; A.dbWaitUntil = 0;
  try {
    A.loadDebrief(); await sleep(400); const c1 = calls, armed = !!A.dbTimer;
    A.show('home'); await sleep(5600);
    return { c1: c1, armed: armed, c2: calls };
  } finally { A.json = realJson; A.loadDebrief = realLoad; A.db = null; }
};
// W39-B: a session ends, he leaves LAPS at 1 s and comes back: a debrief or NOT READY after 6 s, never a skeleton; a loading debrief with no timer starts its load again
window.__dbBack = async () => {
  const A = PhoneApp, realJson = A.json, sleep = ms => new Promise(r => setTimeout(r, ms)); let calls = 0;
  A.json = async u => { throw new Error('offline'); };
  const realLoad = A.loadDebrief; A.loadDebrief = function () { calls++; return realLoad.apply(this, arguments); };
  try {
    A.db = null; A.sessions = null; A.page = 'laps'; A.startDebrief(); await sleep(1000);
    A.show('home'); const dropped = A.db === null; A.show('laps'); await sleep(6000);
    const sk1 = document.querySelectorAll('#main .sk').length;
    A.show('home'); A.db = { loading: true }; A.dbWaitUntil = 0; A.sessions = null; const c0 = calls;
    A.show('laps'); A.db = { loading: true }; A.dbWaitUntil = 0; A.skelName = ''; A.render(); await sleep(6500);
    const sk2 = document.querySelectorAll('#main .sk').length, txt = document.getElementById('main').innerText;
    return { dropped: dropped, sk1: sk1, rearmed: calls > c0, sk2: sk2, notReady: /Not ready/i.test(txt) };
  } finally { A.json = realJson; A.loadDebrief = realLoad; A.db = null; A.dbBusy = false; clearTimeout(A.dbTimer); A.dbTimer = 0; }
};
true
'@
  $null = Cdp-Eval "window.__setScreen('laps-debrief').then(() => true)"
  $s20 =Cdp-JsonAsync "window.__strip(20)"
  Check "W34-A the strip for a 20-lap fixture: 20 bars, P1 the tallest, START $dot P5 and FINISH $dot P2 under the ends, LED FROM L$($s20.expLed), no row per lap, card $([math]::Round($s20.h)) px" ($s20.bars -eq 20 -and $s20.inside -and $s20.tallest -and $s20.ends -eq "START $dot P5 FINISH $dot P2" -and $s20.led -eq "LED FROM L$($s20.expLed)" -and $s20.rows -eq 0 -and -not $s20.wide -and $s20.h -lt 260) ($s20 | ConvertTo-Json -Compress)
  Cdp-Shot (Join-Path $shots 'phone3-strip-20-laps-375.png')
  $s40 = Cdp-JsonAsync "window.__strip(40)"
  Check "W34-A the strip for 40 laps fits 375 px (40 bars all inside, narrowest $([math]::Round($s40.minW,1)) px, no sideways scroll)" ($s40.bars -eq 40 -and $s40.inside -and -not $s40.wide -and $s40.minW -ge 1) ($s40 | ConvertTo-Json -Compress)
  Cdp-Shot (Join-Path $shots 'phone3-strip-40-laps-375.png')
  # W35-B: a lap with no position keeps its bar (dim), so the strip stays to scale; the gap shrinks with the lap count so 200 laps fit
  $h40 = Cdp-JsonAsync "window.__strip(40, [7, 20])"
  Check "W35-B a 40-lap strip with laps 7 and 20 missing: still 40 bars, those two dim ($($h40.dim -join ', ')), all the same width, gap $($h40.gap)" ($h40.bars -eq 40 -and $h40.inside -and (($h40.dim -join ',') -eq '7,20') -and @($h40.dimOp | Where-Object { $_ -ge 0.5 }).Count -eq 0 -and ($h40.maxW - $h40.minW) -lt 1 -and -not $h40.wide -and $h40.gap -eq '2px') ($h40 | ConvertTo-Json -Compress)
  Cdp-Shot (Join-Path $shots 'phone3-strip-40-laps-gaps-375.png')
  $h200 = Cdp-JsonAsync "window.__strip(200, [100])"
  Check "W35-B a 200-lap strip with lap 100 missing fits 375 px: 200 bars all inside, lap 100 dim, narrowest $([math]::Round($h200.minW,2)) px, gap $($h200.gap), no sideways scroll" ($h200.bars -eq 200 -and $h200.inside -and (($h200.dim -join ',') -eq '100') -and -not $h200.wide -and $h200.minW -ge 1 -and $h200.gap -eq '0px') ($h200 | ConvertTo-Json -Compress)
  Cdp-Shot (Join-Path $shots 'phone3-strip-200-laps-375.png')
  $dr = Cdp-JsonAsync "window.__dbRetry()"
  Check "W35-B a failed debrief load tries once more after 5 s, then Not ready (loads $($dr.c1) then $($dr.c2))" ($dr.c1 -eq 1 -and -not $dr.f1 -and $dr.c2 -eq 2 -and $dr.f2) ($dr | ConvertTo-Json -Compress)
  $null = Cdp-Eval "window.__setScreen('laps-debrief').then(() => true)"      # __dbRetry leaves db empty
  $h450 = Cdp-JsonAsync "window.__strip(450)"
  Check "W36-A a 450-lap strip buckets 2 laps a bar: $($h450.bars) bars all inside, no sideways scroll, FINISH P2 kept, narrowest $([math]::Round($h450.minW,2)) px" ($h450.bars -eq 225 -and $h450.inside -and -not $h450.wide -and $h450.minW -ge 1 -and $h450.ends -match 'FINISH . P2$') ($h450 | ConvertTo-Json -Compress)
  Cdp-Shot (Join-Path $shots 'phone3-strip-450-laps-375.png')
  # (2) the tab bar: every label fits its own column at 375 px (AI RACE is the long one)
  $null = Cdp-Eval "window.__setScreen('home-idle').then(() => true)"
  $tabs = Cdp-Json "Array.from(document.querySelectorAll('#tabs button')).map(b => { const s = b.querySelector('span'), br = b.getBoundingClientRect(), sr = s.getBoundingClientRect(); return { t: s.textContent.trim(), colW: br.width, textW: sr.width, fits: sr.left >= br.left - 0.5 && sr.right <= br.right + 0.5 && s.scrollWidth <= Math.ceil(sr.width) + 1 }; })"
  Check "W34-A every tab label fits its column at 375 px ($(@($tabs | ForEach-Object { "$($_.t) $([math]::Round($_.textW))/$([math]::Round($_.colW))" }) -join ', '))" (@($tabs | Where-Object { -not $_.fits }).Count -eq 0 -and @($tabs).Count -eq 5) (($tabs | ConvertTo-Json -Compress))
  # (3) HOME's words: POS, INCIDENTS as a count with x, PAIRED PHONES / FORGET as the guide says
  $null = Cdp-Eval "window.__setScreen('home-session').then(() => true)"
  $hw = Cdp-Json "({ stats: Array.from(document.querySelectorAll('.stats span')).map(e => e.textContent.trim()), inc: (Array.from(document.querySelectorAll('.stats div')).filter(d => /INCIDENTS/i.test(d.textContent)).map(d => d.querySelector('b').textContent)[0] || ''), rows: Array.from(document.querySelectorAll('#main .row b')).map(e => e.textContent.trim()), forget: Array.from(document.querySelectorAll('#main em.arm')).map(e => e.textContent.trim()) })"
  Check "W34-A HOME stats read POS, LAP, INCIDENTS, BEST and the incidents are a count with x ($($hw.stats -join ', '); $($hw.inc))" (($hw.stats -join ',') -eq 'POS,LAP,INCIDENTS,BEST' -and $hw.inc -match '^\d+x$')
  Check 'W34-A the phones list says PAIRED PHONES and FORGET, the words of docs\USER-GUIDE.md' (($hw.rows -contains 'PAIRED PHONES') -and $hw.forget.Count -ge 1 -and (@($hw.forget | Where-Object { $_ -ne 'FORGET' }).Count -eq 0) -and ([IO.File]::ReadAllText((Join-Path $root 'docs\USER-GUIDE.md'), [Text.Encoding]::UTF8) -match 'Paired phones\W+Forget'))
  # (4) SOUND levels are bare numbers like the top screen
  $null = Cdp-Eval "window.__setScreen('sound').then(() => true)"
  $lv = Cdp-Json "Array.from(document.querySelectorAll('.snd .nm span')).map(e => e.textContent.trim())"
  Check "W34-A the SOUND levels are bare numbers, no % ($($lv -join ', '))" ($lv.Count -ge 4 -and @($lv | Where-Object { $_ -match '%' }).Count -eq 0 -and @($lv | Where-Object { $_ -match '^\d+$' }).Count -ge 3)
  # (5) the pairing screen: the hint on one line, each refusal a label (the server's code, else its sentence), a forgotten phone says so
  $null = Cdp-Eval @'
window.__pairCase = async body => {
  const A = PhoneApp, real = window.fetch;
  window.fetch = async () => ({ ok: false, status: 403, json: async () => body });
  try { A.paired = 'need'; A.pairErr = ''; A.skelName = ''; await A.pair('123456'); } finally { window.fetch = real; }
  await new Promise(r => setTimeout(r, 150));
  return (document.querySelector('.pair .err') || {}).textContent || '';
};
// W35-B: a cold open (this page never paired) whose first request gets a 401: the body's code decides the words
window.__coldOpen = async code => {
  const A = PhoneApp, real = window.fetch, mk = A.mock;
  window.fetch = async () => ({ ok: false, status: 401, json: async () => (code ? { pair: true, code: code, label: 'FORGOTTEN BY THE PC' } : { pair: true }) });
  A.mock = null; A.paired = false; A.pairErr = ''; A.skelName = '';
  let thrown = '';
  try { await A.api('/phone/state'); } catch (e) { thrown = e.message; } finally { window.fetch = real; A.mock = mk; }
  await new Promise(r => setTimeout(r, 150));
  return { err: (document.querySelector('.pair .err') || {}).textContent || '', need: A.paired === 'need', thrown: thrown };
};
window.__forgotten = async () => { const A = PhoneApp; A.paired = true; A.pairErr = ''; A.needPair(); await new Promise(r => setTimeout(r, 150)); return (document.querySelector('.pair .err') || {}).textContent || ''; };
window.__hint = () => { const p = document.querySelector('.pair p.hint'); if (!p) return { t: '' }; const cs = getComputedStyle(p); return { t: p.textContent.trim(), lines: Math.round(p.getBoundingClientRect().height / parseFloat(cs.lineHeight)), fits: p.scrollWidth <= p.clientWidth + 1, above: p.getBoundingClientRect().bottom <= document.getElementById('pairCode').getBoundingClientRect().top }; };
true
'@
  # W41-A: every check below is a block that starts from a reset page and mock (window.__reset, tests\phone-layout.js: its comment names the
  # cause) and leaves it reset, so they pass in any order; -Reverse runs them last to first to prove it.
  function Reset-Page($hold) { $null = Cdp-Eval ("window.__reset(" + $(if ($hold) { 'true' } else { 'false' }) + ")") }
  $pairShots = @()
  $e7 = [ordered]@{}
  $e7['leave'] = {
    Reset-Page $false
    $null = Cdp-Eval "window.__setScreen('laps-debrief').then(() => true)"
    $dl = Cdp-JsonAsync "window.__dbLeave()"
    Check "W36-A leaving the page clears the debrief retry: armed $($dl.armed), loads stay $($dl.c1) after 5.6 s on HOME (got $($dl.c2))" ($dl.armed -and $dl.c1 -eq 1 -and $dl.c2 -eq 1) ($dl | ConvertTo-Json -Compress)
    Reset-Page $false
  }
  $e7['hint'] = {
    Reset-Page $true
    $null = Cdp-Eval "window.__setScreen('pair').then(() => true)"
    $hint = Cdp-Json "window.__hint()"
    Check "W34-A the pairing hint is one line above the field ('$($hint.t)')" ($hint.t -eq 'SCAN THE CODE ON THE TOP SCREEN' -and $hint.lines -eq 1 -and $hint.fits -and $hint.above) ($hint | ConvertTo-Json -Compress)
    Reset-Page $false
  }
  $e7['refusals'] = {
    Reset-Page $true
    $null = Cdp-Eval "window.__setScreen('pair').then(() => true)"
    $pairCases = [ordered]@{
      wrong = @{ body = '{"ok":false,"code":"wrong","why":"x"}'; want = 'WRONG CODE' }
      expired = @{ body = '{"ok":false,"code":"expired","why":"x"}'; want = "CODE EXPIRED $dot SCAN AGAIN" }
      locked = @{ body = '{"ok":false,"code":"locked","why":"x"}'; want = "LOCKED $dot TRY IN 60 S" }
      revoked = @{ body = '{"ok":false,"code":"revoked","why":"x"}'; want = 'FORGOTTEN BY THE PC' }
      sentence = @{ body = '{"ok":false,"why":"That code is not right or has expired. Scan the code on the top screen again."}'; want = 'WRONG CODE' }
    }
    foreach ($k in $pairCases.Keys) {
      $got = [string](Cdp-Eval "window.__pairCase($($pairCases[$k].body))")
      Check "W34-A pairing refusal '$k' reads $($pairCases[$k].want)" ($got -eq $pairCases[$k].want) "got '$got'"
      $f = Join-Path $shots "phone3-pair-$k-375.png"; Cdp-Shot $f; $pairShots += $f
    }
    Reset-Page $false
  }
  $e7['forgotten'] = {
    Reset-Page $false
    $null = Cdp-Eval "window.__setScreen('home-idle').then(() => true)"
    Reset-Page $true
    $gone = [string](Cdp-Eval "window.__forgotten()")
    Check 'W34-A a paired phone the PC forgot (a 401 after pairing) reads FORGOTTEN BY THE PC' ($gone -eq 'FORGOTTEN BY THE PC') "got '$gone'"
    $f = Join-Path $shots 'phone3-pair-forgotten-375.png'; Cdp-Shot $f; $pairShots += $f
    Reset-Page $false
  }
  $e7['cold-revoked'] = {
    Reset-Page $false
    $null = Cdp-Eval "window.__setScreen('home-idle').then(() => true)"
    Reset-Page $true
    $co = Cdp-JsonAsync "window.__coldOpen('revoked')"
    Check 'W35-B a cold open, never paired in this page, a mock 401 with code revoked: FORGOTTEN BY THE PC (not a bare pairing screen)' ($co.need -and $co.thrown -eq 'pair' -and $co.err -eq 'FORGOTTEN BY THE PC') ($co | ConvertTo-Json -Compress)
    $f = Join-Path $shots 'phone3-pair-coldopen-revoked-375.png'; Cdp-Shot $f
    Reset-Page $false
  }
  $e7['cold-plain'] = {
    Reset-Page $false
    $null = Cdp-Eval "window.__setScreen('home-idle').then(() => true)"
    Reset-Page $true
    $cb = Cdp-JsonAsync "window.__coldOpen('')"
    Check 'W35-B a cold open with a plain 401 (no code): the bare pairing screen, no error line' ($cb.need -and $cb.err -eq '') ($cb | ConvertTo-Json -Compress)
    Reset-Page $false
  }
  $e7['back'] = {
    Reset-Page $false
    $null = Cdp-Eval "PhoneApp.paired = true; window.__setScreen('laps-debrief').then(() => true)"
    $h901 = Cdp-JsonAsync "window.__strip(901, [5, 6, 7, 8])"
    $tt = Cdp-Json "Array.from(document.querySelectorAll('.bars.strip i')).map(x => x.title).filter(t => /^L(901|5)\b/.test(t))"
    Check "W39-B the 901-lap strip titles: one-lap bucket 'L901 P..', all-missing bucket 'L5-8' ($(@($tt) -join ' | '))" ((@($tt | Where-Object { $_ -match '^L901 P\d+$' }).Count -eq 1) -and (@($tt | Where-Object { $_ -eq 'L5-8' }).Count -eq 1) -and (@($tt | Where-Object { $_ -match '901-901' }).Count -eq 0))
    $dbk = Cdp-JsonAsync "window.__dbBack()"
    Check "W39-B leave LAPS at 1 s with no debrief, return, wait 6 s: dropped, no skeleton; a loading debrief with no timer reloads and ends Not ready, never a skeleton ($($dbk | ConvertTo-Json -Compress))" ($dbk.dropped -and $dbk.sk1 -eq 0 -and $dbk.rearmed -and $dbk.sk2 -eq 0 -and $dbk.notReady) ($dbk | ConvertTo-Json -Compress)
    Reset-Page $false
  }
  $e7keys = @($e7.Keys); if ($Reverse) { [array]::Reverse($e7keys) }
  Write-Output "  (W41-A order: $($e7keys -join ', '))"
  foreach ($k7 in $e7keys) { . $e7[$k7] }
  # one contact sheet of the six pairing pictures
  $bmp = New-Object Drawing.Bitmap (6 * 248 + 8), (667 + 30 + 16); $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::FromArgb(8, 8, 10)); $g.InterpolationMode = 'HighQualityBicubic'
  $font = New-Object Drawing.Font 'Segoe UI', 10; $br2 = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(212, 175, 55)); $i = 0
  foreach ($f in $pairShots) { $img = [Drawing.Image]::FromFile($f); $x = 8 + $i * 248; $g.DrawString(([IO.Path]::GetFileNameWithoutExtension($f) -replace '^phone3-pair-|-375$', ''), $font, $br2, $x, 6); $g.DrawImage($img, $x, 30, 240, [int](240 * $img.Height / $img.Width)); $img.Dispose(); $i++ }
  $g.Dispose(); $bmp.Save((Join-Path $shots 'phone3-sheet-pairing-labels.png'), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  Check 'W34-A contact sheet phone3-sheet-pairing-labels.png written' (Test-Path (Join-Path $shots 'phone3-sheet-pairing-labels.png'))
  Check 'W34-A no JS errors at 375 px' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close
  # (6) landscape with the keyboard: the tab bar steps aside while the search field has focus, so the field and the list keep the room
  foreach ($kb in @(@{ w = 852; h = 393; tag = 'landscape' }, @{ w = 852; h = 193; tag = 'keyboard-up' })) {
    Cdp-Open "$api/phone/index.html?asphone=1" $kb.w $kb.h (10900 + (Get-Random -Maximum 90))
    $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
    $null = Cdp 'Emulation.setSafeAreaInsetsOverride' @{ insets = @{ top = 0; bottom = 21; left = 59; right = 59 } }
    $null = Cdp 'Emulation.setFocusEmulationEnabled' @{ enabled = $true }   # headless: the page counts as focused, so focusin fires
    $null = Cdp-Eval $layoutJs
    $null = Cdp-Eval "window.__setScreen('setup').then(() => true)"
    $before = Cdp-Json "({ tabs: getComputedStyle(document.getElementById('tabs')).display, scrollH: document.getElementById('scroll').clientHeight })"
    $null = Cdp-Eval "document.getElementById('findText').focus(); true"
    Start-Sleep -Milliseconds 300
    $during = Cdp-Json "(() => { const f = document.getElementById('findText').getBoundingClientRect(); return { tabs: getComputedStyle(document.getElementById('tabs')).display, scrollH: document.getElementById('scroll').clientHeight, focused: document.activeElement.id, fieldIn: f.top >= 0 && f.bottom <= window.innerHeight, typing: document.body.classList.contains('typing') }; })()"
    Cdp-Shot (Join-Path $shots "phone3-search-$($kb.tag)-$($kb.w)x$($kb.h).png")
    $null = Cdp-Eval "document.getElementById('findText').blur(); true"
    Start-Sleep -Milliseconds 300
    $after = Cdp-Json "({ tabs: getComputedStyle(document.getElementById('tabs')).display, typing: document.body.classList.contains('typing') })"
    Check "W34-A $($kb.w)x$($kb.h): focus in the search field hides the tab bar (list $($before.scrollH) -> $($during.scrollH) px), the field stays in view, blur brings the tabs back" ($before.tabs -ne 'none' -and $during.focused -eq 'findText' -and $during.tabs -eq 'none' -and $during.typing -and $during.scrollH -gt $before.scrollH -and $during.fieldIn -and $after.tabs -ne 'none' -and -not $after.typing) (($before, $during, $after | ConvertTo-Json -Compress))
    Check "W34-A no JS errors at $($kb.w)x$($kb.h)" ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
    Cdp-Close
  }

  Section '7f. W34-B: the phone debrief is REVIEW''s (rows from /api/review, the fallback, the label lint)'
  Assert-RigFreeIf
  $dot = [string][char]0xB7
  $rvRaw = [IO.File]::ReadAllText((Join-Path $root 'tests\fixtures\review\card-race-ra.json'), [Text.Encoding]::UTF8)
  Cdp-Open "$api/phone/index.html?asphone=1" 375 667 (10900 + (Get-Random -Maximum 90))
  $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
  $null = Cdp 'Emulation.setSafeAreaInsetsOverride' @{ insets = @{ top = 20; bottom = 0; left = 0; right = 0 } }
  $null = Cdp-Eval $layoutJs
  $null = Cdp-Eval "window.__rv = $rvRaw; true"
  $null = Cdp-Eval "window.__setScreen('laps-debrief').then(() => true)"
  # the rows as drawn: every static row as label, tail, figure; the header; the strip's LED FROM
  $null = Cdp-Eval @'
window.__rvRows = async rv => {
  const A = PhoneApp; A.db.rv = rv; A.skelName = ''; A.render(); await new Promise(r => setTimeout(r, 250));
  const t = x => (x.textContent || '').replace(/\s+/g, ' ').trim(), rows = Array.from(document.querySelectorAll('#main .row.static'));
  return { head: (document.querySelector('#main .res') || { textContent: '' }).textContent, lbls: Array.from(document.querySelectorAll('#main .card > .lbl')).map(t),
    rows: rows.map(r => ({ b: t(r.querySelector('b')), s: r.querySelector('span') ? t(r.querySelector('span')) : '', em: t(r.querySelector('em')), h: r.getBoundingClientRect().height })),
    led: (document.querySelector('.led') || {}).textContent || '', old: /CLEAN LAPS|TOP 5|CLASS BEST|GAP TO P1/.test(document.getElementById('main').innerText),
    wide: document.getElementById('scroll').scrollWidth > document.getElementById('scroll').clientWidth };
};
true
'@
  $r = Cdp-JsonAsync "window.__rvRows(window.__rv)"
  $line = @($r.rows | ForEach-Object { "$($_.b) | $($_.s) | $($_.em)" })
  Write-Output "  rows: $($r.head) // $($line -join ' // ') // $($r.led)"
  Check "W34-B the header reads P1 $dot FROM P20 8x +0.8 S ($($r.head))" ($r.head -eq ("P1$dot FROM P208x+0.8 S"))
  Check "W34-B MEDIAN 1:25.501, FIELD 1:24.584 with +0.917" (($line -contains 'MEDIAN |  | 1:25.501') -and ($line -contains 'FIELD | +0.917 | 1:24.584'))
  Check "W34-B BEST 1:24.499 with 20 OF 20 $dot +1.748, OPTIMAL 1:23.653, FASTEST 1:22.751" (($line -contains "BEST | 20 OF 20 $dot +1.748 | 1:24.499") -and ($line -contains 'OPTIMAL |  | 1:23.653') -and ($line -contains 'FASTEST |  | 1:22.751'))
  Check "W34-B the TIME LOST rows, one per corner, n OF m CLEAN HERE and the loss" (($line -contains 'TURN 1 | 8 OF 11 CLEAN HERE | +0.208') -and ($line -contains 'TURN 4 | 7 OF 11 CLEAN HERE | +0.186') -and ($line -contains 'TURN 3 | 9 OF 11 CLEAN HERE | +0.096'))
  Check "W34-B the incidents read INCIDENT $dot L2 $dot T1, a lap with no turn INCIDENT $dot L3" (($line -contains "INCIDENT $dot L2 $dot T1 |  | ") -and ($line -contains "INCIDENT $dot L3 |  | ") -and ($line -contains "INCIDENT $dot L7 $dot T3 |  | "))
  Check "W34-B LED FROM L10 under the strip ($($r.led))" ($r.led -eq 'LED FROM L10')
  Check "W34-B TOP 5 %, CLEAN LAPS, CLASS BEST and GAP TO P1 are gone" (-not $r.old)
  $hmin = ($r.rows | ForEach-Object { $_.h } | Measure-Object -Minimum).Minimum
  Check "W34-B each row is a 64 px target at least (smallest $([math]::Round($hmin,1)) px), nothing scrolls sideways" ($hmin -ge 63.5 -and -not $r.wide)
  # the lint: the words the phone can show are review.js's own words
  $rvJs = [IO.File]::ReadAllText((Join-Path $root 'dash\www\app\pages\review.js'), [Text.Encoding]::UTF8)
  $words = @(([string](Cdp-Eval "Object.values(PhoneApp.RV).join('|')")) -split [regex]::Escape("|"))
  $miss = @($words | Where-Object { -not $rvJs.Contains($_) })
  Check "W34-B lint: every row word the phone can show is one review.js shows ($($words -join ', '))" ($words.Count -eq 8 -and $miss.Count -eq 0) ("not in review.js: $($miss -join ', ')")
  $rendered = @($r.rows | ForEach-Object { $_.b }) + @($r.rows | ForEach-Object { $_.s })
  $stray = @($rendered | Where-Object { $_ -and $_ -notmatch '^(TURN \d|INCIDENT|\d+ OF \d+ CLEAN HERE$|\d+ OF \d+ )' -and ($words -notcontains $_) -and $_ -notmatch '^[+]\d' })
  Check "W34-B lint: every label and tail drawn is one of those words, a corner or a figure ($($stray -join ', '))" ($stray.Count -eq 0)
  # W51 (findings-pass-41 items 1-2): an official race on the phone says OFFICIAL . GR86 CUP, SOF, 4x / 17 and FROM P20 (a start-equals-field race)
  $offRaw = [IO.File]::ReadAllText((Join-Path $root 'tests\fixtures\review\card-race-official.json'), [Text.Encoding]::UTF8)
  $null = Cdp-Eval "window.__rvOff = $offRaw; true"
  $o = Cdp-JsonAsync "window.__rvRows(window.__rvOff)"
  Write-Output "  official: $($o.head) // labels $(@($o.lbls) -join ' / ')"
  Check "W51 the label reads OFFICIAL $dot GR86 CUP ($(@($o.lbls) -join ' / '))" (@($o.lbls) -contains ("OFFICIAL $dot GR86 CUP"))
  Check "W51 the result line carries FROM P20, SOF 1450 and 4x / 17 ($($o.head))" (($o.head -match 'FROM P20') -and ($o.head -match 'SOF 1450') -and ($o.head -match '4x\s*/\s*17'))
  $w51Dir = Join-Path $root 'tests\shots\rework'; New-Item -ItemType Directory -Force $w51Dir | Out-Null
  Cdp-Shot (Join-Path $w51Dir 'w51-phone-debrief.png')
  $null = Cdp-Eval "(() => { const rv = JSON.parse(JSON.stringify(window.__rvOff)); rv.session.result.official = false; rv.session.result.ai = true; rv.session.result.series = ''; rv.session.result.sof = null; rv.session.result.incLimit = null; window.__rvAi = rv; return true; })()"
  $ai = Cdp-JsonAsync "window.__rvRows(window.__rvAi)"
  Check "W51 an AI field says AI RACE with no SOF and 4x alone ($(@($ai.lbls) -join ' / '), $($ai.head))" ((@($ai.lbls) -contains 'AI RACE') -and ($ai.head -notmatch 'SOF') -and ($ai.head -notmatch '/ 17'))
  $null = Cdp-Eval "window.PhoneApp.db.rv = null; true"
  # no race in the review: today's /debrief rows stay
  $f = Cdp-JsonAsync "window.__rvRows(null)"
  Check "W34-B a review with no race falls back to the /debrief rows ($($f.lbls -join ', '))" (($f.lbls -contains 'Position by lap') -and ($f.lbls -contains 'Result') -and (@($f.rows | ForEach-Object { $_.b }) -contains 'GAP TO P1'))
  $null = Cdp-JsonAsync "window.__rvRows(window.__rv)"
  Cdp-Shot (Join-Path $shots 'phone3-debrief-review.png')
  Check 'W34-B picture phone3-debrief-review.png written' (Test-Path (Join-Path $shots 'phone3-debrief-review.png'))
  Check 'W34-B no JS errors' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close

  Section '8. SETUP search: the fragment filters the drives /mydrive offers on the phone itself (1,000 fixture drives)'
  Assert-RigFreeIf
  Cdp-Open "$api/phone/index.html?asphone=1" 393 852 (10900 + (Get-Random -Maximum 90))
  $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!document.getElementById('main')" 15
  # 1,000 real pick rows plus a stale incomplete row; no PC, no iRacing UI, no request per keystroke
  $null = Cdp-Eval @'
(() => {
  const cars = ['Chevrolet Corvette Z06 GT3.R', 'Ferrari 296 GT3', 'BMW M4 GT3', 'Porsche 911 GT3 R (992)', 'Mercedes-AMG GT3 2020 EVO', 'McLaren 720S GT3 EVO', 'Audi R8 LMS GT3', 'Lamborghini Huracan GT3 EVO2'];
  const tracks = ['Road Atlanta', 'Sebring International Raceway', 'Lime Rock Park', 'Circuit de Spa-Francorchamps', 'Nordschleife Industriefahrten', 'Watkins Glen International', 'Virginia International Raceway', 'Long Beach Street Circuit'];
  const list = [];
  for (let i = 0; i < 1000; i++) { const car = cars[i % cars.length], track = tracks[(i * 3) % tracks.length];
    list.push({ id: 'r' + ('00000000' + i.toString(16)).slice(-8), car: car, carShort: car, track: track, trackShort: track, ago: 'today', chosen: false }); }
  list[0] = { id: 'r00000000', car: 'Chevrolet Corvette Z06 GT3.R', carShort: 'CORVETTE GT3', track: 'Road Atlanta', trackShort: 'ROAD ATLANTA', ago: 'today', chosen: false };
  list.push({ id: 'rdeadbeef', car: 'Chevrolet Corvette Z06 GT3.R', carShort: 'CORVETTE GT3', track: '', trackShort: '', ago: 'today', chosen: false });
  window.__searchState = { list: list, chosen: null, rejectPick: false, starts: [] };
  window.__md = () => { const ch = window.__searchState.chosen;
    return { ready: true, open: true, session: false, driving: false, busy: '', phase: '', msg: '',
      choice: { has: !!ch, car: ch ? ch.car : '', carShort: ch ? ch.carShort : '', track: ch ? ch.track : '', trackShort: ch ? ch.trackShort : '', layout: ch ? ch.track : '', damage: 'off', fav: false },
      all: window.__searchState.list, recent: window.__searchState.list.slice(0, 7), favs: [], gain: null, results: null, current: null, draft: null }; };
  const st = { t: Date.now(), connected: false, onTrack: false, driving: false, replay: false, track: '', car: '', session: '', pos: 0, lap: 0, inc: 0, speed: 0, fuel: 0, best: 0, last: 0, pits: false, towWait: false, nav: { to: '', seq: 0, driving: false }, phone: { allowed: true, lan: true, paired: 1 }, health: { apps: [{ id: 'deck', name: 'Stream Deck', state: 'ok' }, { id: 'ui', name: 'iRacing UI', state: 'ok' }, { id: 'sim', name: 'Sim', state: 'off' }] } };
  PhoneApp.db = null;   // W34-A: only connected true to false opens the debrief; this section tests SETUP
  PhoneApp.mock = url => { const p = url.split('?')[0];
    if (p === '/phone/state') return st;
    if (p === '/mydrive') return window.__md();
    if (p === '/api/do') { const id = decodeURIComponent((url.split('a=')[1] || '')).split('&')[0]; const hit = window.__searchState.list.find(x => x.id === id); if (url.indexOf('c=mdpick') >= 0) { if (window.__searchState.rejectPick || !hit || !hit.car || !hit.track) return null; window.__searchState.chosen = hit; } if (url.indexOf('c=mdstart') >= 0) { const c = window.__searchState.chosen; if (!c || !c.car || !c.track) return null; window.__searchState.starts.push({ car: c.car, track: c.track }); } return true; }
    return null; };
  return true;
})()
'@
  # 10 common fragments: the drive they name must come back first
  $null = Cdp-Eval "PhoneApp.md = window.__md(); PhoneApp.q = ''; true"
  $combos = Cdp-Json "[['atl','Road Atlanta'],['cor','Corvette Z06 GT3.R'],['seb','Sebring'],['lim','Lime Rock'],['spa','Spa-Francorchamps'],['nord','Nordschleife'],['wat','Watkins Glen'],['vir','Virginia'],['bmw','BMW M4 GT3'],['fer','Ferrari 296 GT3']].map(p => { const r = PhoneApp.filterCombos(p[0]); return { f: p[0], want: p[1], first: r.length ? (r[0].car + ' \u00b7 ' + r[0].track) : '', n: r.length }; })"
  $miss = @($combos | Where-Object { $_.n -lt 1 -or $_.first -notmatch [regex]::Escape($_.want) })
  Check "10 common fragments each name their drive first" ($miss.Count -eq 0) (($miss | ForEach-Object { "$($_.f)->$($_.first)" }) -join '; ')
  # 1,000 fixture drives filtered on the phone in one pass
  $perf = Cdp-Json "(function(){ const t0 = performance.now(); const r = PhoneApp.filterCombos('atl'); return { ms: performance.now() - t0, n: r.length, total: PhoneApp.comboList().length }; })()"
  Check "1,000 drives filter in <= 100 ms ($($perf.n) matches of $($perf.total))" ($perf.ms -le 100 -and $perf.total -eq 1000) "$([math]::Round($perf.ms,2)) ms"
  # the user journey selects the intended Corvette/Road Atlanta pair, then starts it: two action taps
  $atl = Cdp-JsonAsync @'
(async () => {
  const A = PhoneApp, w = ms => new Promise(r => setTimeout(r, ms));
  A.dry = false; A.paired = true; A.sent = []; A.q = ''; A.md = null; A.autoId = '';
  A.show('setup');
  for (let i = 0; i < 60 && !A.md; i++) await w(25);
  const inp = document.getElementById('findText');
  if (!inp) return { err: 'no search box' };
  const t0 = performance.now();
  inp.value = 'atl'; inp.dispatchEvent(new Event('input', { bubbles: true })); await w(40);
  const row = document.querySelector('#uFound .row');
  const first = row ? row.textContent.replace(/\s+/g, ' ').trim() : '';
  const nRows = document.querySelectorAll('#uFound .row').length;
  let taps = 0;
  const target = Array.from(document.querySelectorAll('#uFound .row')).find(b => b.textContent.indexOf('Corvette') >= 0 && b.textContent.indexOf('Road Atlanta') >= 0);
  if (target) { target.click(); taps++; await A.poll(); await w(40); }
  const selected = window.__searchState.chosen;
  const start = document.querySelector('#dock .big[data-c=mdstart]');
  const lit = !!start && !start.disabled;
  if (start && lit) { start.click(); taps++; }
  await w(30);
  return { first: first, n: nRows, taps: taps, lit: lit, car: selected && selected.car, track: selected && selected.track, starts: window.__searchState.starts.slice(), ms: Math.round(performance.now() - t0) };
})()
'@
  Check '"atl" shows Road Atlanta first' ($atl.first -match 'Road Atlanta') $atl.first
  Check 'Corvette + Road Atlanta takes two selection/action taps' ($atl.taps -eq 2 -and $atl.car -eq 'Chevrolet Corvette Z06 GT3.R' -and $atl.track -eq 'Road Atlanta') "$($atl.taps) taps; $($atl.car) / $($atl.track)"
  Check '"atl" reaches it in <= 1.5 s' ($atl.ms -le 1500) "$($atl.ms) ms"
  Check 'START is lit and reaches the production start command for the selected pair' ($atl.lit -eq $true -and $atl.starts.Count -eq 1 -and $atl.starts[0].car -eq 'Chevrolet Corvette Z06 GT3.R' -and $atl.starts[0].track -eq 'Road Atlanta') (ConvertTo-Json $atl.starts -Compress)
  # no result row can lack a valid live pick id or either member of its pair
  $rows = Cdp-Json "Array.from(document.querySelectorAll('#uFound .row')).map(b => ({ c: b.dataset.c, a: b.dataset.a }))"
  $badRow = @($rows | Where-Object { $_.c -ne 'mdpick' -or $_.a -notmatch '^[rfs][0-9a-f]{8}$' })
  Check "every result row is a startable drive ($($rows.Count) rows)" ($rows.Count -gt 0 -and $badRow.Count -eq 0) (($badRow | ForEach-Object { $_.c + '/' + $_.a }) -join ', ')
  $null = Cdp-Eval "PhoneApp.md = window.__md(); PhoneApp.q = 'cor'; PhoneApp.renderFound(); true"
  $stale = Cdp-Eval "Array.from(document.querySelectorAll('#uFound .row')).some(b => b.dataset.a === 'rdeadbeef')"
  Check 'incomplete stale /mydrive row is excluded from search results' ($stale -eq $false)
  Cdp-Shot (Join-Path $shots 'phone-setup-search.png')
  # a fragment with no drive is a plain no-match state, never a dead row
  $null = Cdp-Eval "PhoneApp.q = 'zzzzzz'; PhoneApp.renderFound(); true"
  $nm = Cdp-Eval "!!document.querySelector('#uFound .nomatch') && document.querySelectorAll('#uFound .row').length === 0"
  Check 'a fragment with no drive shows the no-match state, no dead row' ($nm -eq $true)
  # one match is picked for him (one mdpick, no tap); two matches wait for a tap
  $auto = Cdp-JsonAsync @'
(async () => {
  const A = PhoneApp, w = ms => new Promise(r => setTimeout(r, ms));
  window.__searchState.list = [
    { id: 'r11111111', car: 'Porsche 963 GTP', carShort: '963 GTP', track: 'Daytona International Speedway', trackShort: 'Daytona', ago: 'today', chosen: false },
    { id: 'r22222222', car: 'BMW M4 GT3', carShort: 'BMW GT3', track: 'Lime Rock Park', trackShort: 'LIME ROCK', ago: 'today', chosen: false }];
  window.__searchState.chosen = null;
  A.md = window.__md(); A.q = ''; A.autoId = ''; A.sent = []; A.dry = true;
  A.q = 'daytona'; A.renderFound(); await w(20);
  return { rows: document.querySelectorAll('#uFound .row').length, sent: A.sent.slice() };
})()
'@
  Check 'a single match is picked for him, no tap (one mdpick)' ($auto.rows -eq 1 -and @($auto.sent | Where-Object { $_ -eq '/api/do?c=mdpick&a=r11111111' }).Count -eq 1) ("rows=$($auto.rows) sent=$(@($auto.sent) -join ',')")
  $reject = Cdp-JsonAsync @'
(async () => {
  const A = PhoneApp, w = ms => new Promise(r => setTimeout(r, ms));
  window.__searchState.list = [{ id: 'r33333333', car: 'Porsche 963 GTP', carShort: '963 GTP', track: 'Daytona International Speedway', trackShort: 'Daytona', ago: 'today', chosen: false }];
  window.__searchState.chosen = null; window.__searchState.rejectPick = true;
  A.md = window.__md(); A.md.choice = { has: true, car: 'Old car', track: 'Old track', carShort: 'Old', trackShort: 'Old', layout: '', damage: 'off', fav: false };
  A.q = 'daytona'; A.autoId = ''; A.dry = false; A.sent = [];
  A.renderSetup(); await w(80);
  const start = document.querySelector('#dock .big[data-c=mdstart]');
  return { has: A.md.choice.has, car: A.md.choice.car, track: A.md.choice.track, disabled: !!start && start.disabled };
})()
'@
  Check 'a rejected unique auto-pick clears the old choice and keeps START disabled' (-not $reject.has -and -not $reject.car -and -not $reject.track -and $reject.disabled) (ConvertTo-Json $reject -Compress)
  $null = Cdp-Eval 'window.__searchState.rejectPick = false'
  $amb = Cdp-JsonAsync @'
(async () => {
  const A = PhoneApp, w = ms => new Promise(r => setTimeout(r, ms));
  window.__searchState.list = [
    { id: 'r11111111', car: 'Porsche 963 GTP', carShort: '963 GTP', track: 'Daytona International Speedway', trackShort: 'Daytona', ago: 'today', chosen: false },
    { id: 'r22222222', car: 'BMW M4 GT3', carShort: 'BMW GT3', track: 'Lime Rock Park', trackShort: 'LIME ROCK', ago: 'today', chosen: false }];
  window.__searchState.chosen = null;
  A.md = window.__md(); A.q = ''; A.autoId = ''; A.sent = []; A.dry = true;
  A.q = 'g'; A.renderFound(); await w(20);
  return { rows: document.querySelectorAll('#uFound .row').length, sent: A.sent.slice() };
})()
'@
  Check 'several matches wait for a tap (no mdpick sent)' ($amb.rows -ge 2 -and @($amb.sent).Count -eq 0) ("rows=$($amb.rows) sent=$(@($amb.sent) -join ',')")
  Check 'no JS errors in the search section' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close

  Section '9. the debrief mirror (D-05): a just-ended session shows the same debrief within 60 s, with the same four buttons'
  Assert-RigFreeIf
  Cdp-Open "$api/phone/index.html?asphone=1" 393 852 (10900 + (Get-Random -Maximum 90))
  $null = Wait-Until "typeof PhoneApp !== 'undefined' && !!(PhoneApp || {}).show" 15
  # W11-A: the page's own 2 s timer (setInterval(() => this.poll())) has no handle, so it is gated instead: poll() does nothing until the
  # mock and the reset below are in place, and a real /phone/state poll still in flight is waited out first (it set st / wasConnected
  # from the real server in the middle of the reset: the section's one flake). The gate opens after the mock, then the page's own timer
  # drives the retries exactly as before.
  $null = Cdp-Eval "(() => { if (!window.__poll0) window.__poll0 = PhoneApp.poll; window.__pollGate = false; PhoneApp.poll = function () { return window.__pollGate ? window.__poll0.apply(PhoneApp, arguments) : Promise.resolve(); }; return true; })()"
  $null = Wait-Until "!PhoneApp.polling" 15
  $null = Cdp-Eval @'
(() => {
  const race = { ok: true, race: true, id: 's20261012-120000-1',
    meta: { track: 'Lime Rock Park', trackName: 'LIMEROCK 2019 GP', config: 'Grand Prix', type: 'Race', startMs: 1674300000000 },
    result: { finishPosition: 3, startPosition: 7, classPosition: 3, iratingChange: 12, gapToWinner: 4.2, incidents: 2, cleanLaps: 8, totalLaps: 10 },
    positionByLap: [{ lap: 1, position: 7 }, { lap: 2, position: 6 }, { lap: 3, position: 5 }, { lap: 4, position: 4 }, { lap: 5, position: 3 }],
    pace: { hisBest: 83.328, classBest: 82.289, hisMedian: 84.275, classMedian: 85.949, top5: 82.700, n: 20 },
    corners: [{ n: 10, label: 'T10a', loss: 0.42 }, { n: 3, label: 'T3', loss: 0.21 }],
    incidents: [{ lap: 8, corner: 'T10a', type: '2x' }],
    bar: { recId: '20261012-120000-roadatlanta', saved: false, shareId: 'x.ibt:8', deepDive: { id: 'x.ibt', lap: 8, corner: 'T10a', cornerN: 10 } } };
  const sessions = { sessions: [{ file: 'x.ibt', track: 'Road Atlanta', car: 'Chevrolet Corvette Z06 GT3.R', type: 'Race', laps: 10, best: 83.328, ts: 1674300000000 }] };
  // W34-A: a cold open stays on HOME; the debrief opens on the connected -> not connected edge (the test makes it below).
  window.__dbConnected = false;
  window.__dbSessionReads = 0;
  PhoneApp.mock = url => {
    const p = url.split('?')[0];
    if (p === '/phone/state') return { t: Date.now(), connected: !!window.__dbConnected, onTrack: false, driving: false, replay: false, track: '', car: '', session: '', pos: 0, lap: 0, inc: 0, speed: 0, fuel: 0, best: 0, last: 0, pits: false, towWait: false, nav: { to: '', seq: 0, driving: false }, phone: { allowed: true, lan: true, paired: 1 }, health: { apps: [] } };
    if (p === '/sessions') { window.__dbSessionReads++; return window.__dbSessionReads < 2 ? { sessions: [] } : sessions; }
    if (p === '/debrief') return race;
    if (p === '/vault') return { cosworth: { installed: true } };
    if (p === '/api/do') return true;
    return null;
  };
  PhoneApp.sessions = null; PhoneApp.sessionsAt = 0;   // F2: a pretend irdash (-Api) answers /sessions from its fixture at start-up; the mirror must find the session itself
  PhoneApp.paired = true; PhoneApp.dry = true; PhoneApp.sent = []; PhoneApp.db = null; PhoneApp.wasConnected = false; PhoneApp.st = null; PhoneApp.page = 'home'; PhoneApp.skelName = '';
  return true;
})()
'@
  # W34-A item 1: a cold open (no session at the first poll, nor at the next ones) stays on HOME and reads no session
  $null = Cdp-Eval "(async () => { window.__pollGate = true; await PhoneApp.poll(); return 1; })()"
  Start-Sleep -Seconds 5
  Check 'W34-A a cold open with no session stays on HOME: no debrief, no session read' ((Cdp-Eval 'PhoneApp.page') -eq 'home' -and (Cdp-Eval 'PhoneApp.db === null') -eq $true -and (Cdp-Eval 'window.__dbSessionReads') -eq 0) "page=$(Cdp-Eval 'PhoneApp.page') reads=$(Cdp-Eval 'window.__dbSessionReads')"
  $null = Cdp-Eval "window.__dbConnected = true; true"
  $on9 = Wait-Until "PhoneApp.wasConnected === true" 10
  Check 'W34-A with a session on, still no debrief' ($on9 -and (Cdp-Eval 'PhoneApp.db === null') -eq $true -and (Cdp-Eval 'PhoneApp.page') -eq 'home')
  $sw9 = [Diagnostics.Stopwatch]::StartNew()
  $null = Cdp-Eval "window.__dbConnected = false; true"
  $shown =Wait-Until "PhoneApp.db && PhoneApp.db.data && PhoneApp.db.data.ok === true" 60
  $secs9 = $sw9.Elapsed.TotalSeconds
  if (-not $shown) { Write-Output ("  DIAG  PhoneApp.db = " + [string](Cdp-Eval "JSON.stringify(PhoneApp.db)") + " | PhoneApp.page = " + [string](Cdp-Eval "PhoneApp.page") + " | sessionReads = " + [string](Cdp-Eval "window.__dbSessionReads") + " | wasConnected = " + [string](Cdp-Eval "PhoneApp.wasConnected")) }
  Check "W34-A a session that just ended (connected to not) opens the debrief, and it retries the newest session within 60 s ($([math]::Round($secs9,1)) s; $((Cdp-Eval 'window.__dbSessionReads')) session reads)" ($shown -and $secs9 -le 60 -and (Cdp-Eval 'window.__dbSessionReads') -ge 2 -and -not (Cdp-Eval 'PhoneApp.wasConnected'))
  Check 'it opens in the LAPS tab' ((Cdp-Eval 'PhoneApp.page') -eq 'laps')
  $null = Cdp-Eval "PhoneApp.render(); true"
  Start-Sleep -Milliseconds 300
  $txt = [string](Cdp-Eval "document.getElementById('main').innerText")
  Check 'the same result, pace, position-by-lap, corner and incident numbers as the top screen are on the phone' ($txt -match 'P3' -and $txt -match '1:23\.328' -and $txt -match 'Position by lap' -and $txt -match 'START . P7' -and $txt -match 'FINISH . P3' -and $txt -match 'T10a' -and $txt -match 'Lap 8' -and $txt -match '2x')
  # W8-P (findings-pass-6 item 4): the race card reads as one thing
  $lbls = Cdp-Json "Array.from(document.querySelectorAll('#main .card > .lbl')).map(e => e.textContent.trim().toUpperCase())"
  $big = [string](Cdp-Eval "document.querySelector('#main .big2').textContent.trim()")
  Check "W8-P the track is named as REVIEW names it, not by iRacing's raw id ('$big')" ($big -eq ('Lime Rock Park ' + [char]0xB7 + ' Grand Prix') -and $big -notmatch 'LIMEROCK')
  $cfgIn = Cdp-Eval "(() => { const m = { track: 'Lime Rock Park GP', config: 'GP', type: 'Race' }; PhoneApp.db.data.meta = m; PhoneApp.render(); const t = document.querySelector('#main .big2').textContent.trim(); PhoneApp.db.data.meta = { track: 'Lime Rock Park', trackName: 'LIMEROCK 2019 GP', config: 'Grand Prix', type: 'Race', startMs: 1674300000000 }; PhoneApp.render(); return t; })()"
  Check "W8-P a layout the track name already holds is not repeated ('$cfgIn')" ($cfgIn -eq 'Lime Rock Park GP')
  Check "W8-P no label is used twice in a row, and none is the word RACE twice ($($lbls -join ','))" (@(0..($lbls.Count - 2) | Where-Object { $lbls[$_] -eq $lbls[$_ + 1] }).Count -eq 0 -and @($lbls | Where-Object { $_ -eq 'RACE' }).Count -le 1)
  Check 'W8-P CLASS P3 is dropped when it only repeats the result P3 (one class), GAP TO P1 and CLEAN LAPS stay' ($txt -notmatch 'CLASS\s*P3' -and $txt -match 'GAP TO P1' -and $txt -match 'CLEAN LAPS')
  $multi = [string](Cdp-Eval "(() => { PhoneApp.db.data.result.classPosition = 1; PhoneApp.render(); const t = document.getElementById('main').innerText; PhoneApp.db.data.result.classPosition = 3; PhoneApp.render(); return t; })()")
  Check 'W8-P a multiclass race (class P1, overall P3) keeps its CLASS row' ($multi -match 'CLASS\s*P1')
  Check 'the phone omits redundant Actions and unhelpful No debrief copy' ($txt -notmatch 'Actions|No debrief')
  # W9-B (findings-pass-7 item 5): debrief.cs's result now carries fieldSize; started last of the field (START skips qualifying) is P11 · FROM P20
  $fromBack = [string](Cdp-Eval "(() => { const r = PhoneApp.db.data.result, keep = Object.assign({}, r); Object.assign(r, { finishPosition: 11, startPosition: 20, fieldSize: 20, classPosition: 11 }); PhoneApp.render(); const e = document.querySelector('#main .res'), t = e ? e.textContent : '', up = !!(e && e.querySelector('.from.up')); PhoneApp.db.data.result = keep; PhoneApp.render(); return t + '|' + up; })()")
  Check "W9-B the RESULT card from the back of the grid: P11 · FROM P20, no triangle, no /20, the result's green ($fromBack)" ($fromBack -eq ('P11' + [char]0xB7 + ' FROM P202xiR EST +12|true'))
  $fromMid = [string](Cdp-Eval "(() => { const r = PhoneApp.db.data.result, keep = Object.assign({}, r); Object.assign(r, { finishPosition: 3, startPosition: 7, fieldSize: 20 }); PhoneApp.render(); const e = document.querySelector('#main .res'), t = e ? e.textContent : ''; PhoneApp.db.data.result = keep; PhoneApp.render(); return t; })()")
  Check "W9-B the RESULT card from P7 of 20 keeps the triangle: P3 /20 ▲4 ($fromMid)" ($fromMid -match ('^P3/20' + [char]0x25B2 + '4'))
  $btns = Cdp-Json "Array.from(document.querySelectorAll('#main [data-db]')).map(b => ({ db: b.dataset.db, id: b.dataset.dbid, label: b.textContent.trim() }))"
  Check 'P5 (findings-pass-5 item 7): two one-press buttons, SAVE and SHARE (no COSWORTH, no DEEP DIVE on the phone)' ($btns.Count -eq 2 -and (($btns | ForEach-Object { $_.db }) -join ',') -eq 'save,share' -and (($btns | ForEach-Object { $_.label }) -join ',') -eq 'SAVE,SHARE') (($btns | ForEach-Object { $_.label }) -join ',')
  $sent9 = [string](Cdp-Eval "(async () => { PhoneApp.sent = []; const b = document.querySelector('#main [data-db=save]'); await PhoneApp.dbAct('save', b.dataset.dbid, b); await PhoneApp.dbAct('share', b.dataset.dbid, b); return (PhoneApp.sent || []).join('|'); })()")
  Check 'SAVE and SHARE send the deck commands with the debrief id' ($sent9 -match 'db-save&a=s20261012-120000-1' -and $sent9 -match 'db-share&a=s20261012-120000-1') $sent9
  # P5 (findings-pass-5 item 7): LAST SESSION and LAPS skip what REVIEW skips: an abandoned restart (a race, one lap, no lap time) and a
  # session with no clean lap; the newest real drive is the one they open
  $pick = [string](Cdp-Eval "(() => { const s = [{ file: 'restart.ibt', type: 'Race', laps: 1, best: null, counted: 0 }, { file: 'dirty.ibt', type: 'Practice', laps: 3, best: null, counted: 0 }, { file: 'race.ibt', type: 'Race', laps: 12, best: 58.789, counted: 8 }, { file: 'old.ibt', type: 'Practice', laps: 5, best: 59.1, counted: 5 }]; return s.filter(x => PhoneApp.counts(x)).map(x => x.file).join(); })()")
  Check "P5 the phone's last drive skips the abandoned restart and the session without a clean lap ($pick)" ($pick -eq 'race.ibt,old.ibt') $pick
  Cdp-Shot (Join-Path $shots 'phone-debrief.png')
  Check 'no JS errors in the debrief mirror' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
  Cdp-Close
}
catch { Write-Output "  FAIL  $($_.Exception.Message) $($_.ScriptStackTrace)"; $script:fail++ }
finally {
  if (-not $LayoutOnly) {
    try { Invoke-WebRequest -UseBasicParsing "$api/api/test/end" -TimeoutSec 8 | Out-Null } catch { }
    # forget the test phones (never leave a token behind): the two named Test*, and the one the app paired in the browser
    try {
      $d = (Http "$api/phone/devices").body | ConvertFrom-Json
      foreach ($x in $d.devices) { if ($x.name -like 'Test*' -or ($devId3 -and $x.id -eq $devId3)) { $null = Http "$api/phone/revoke?id=$($x.id)" } }
    } catch { }
    Remove-Item $hook -Force -ErrorAction SilentlyContinue
    Remove-Item $lock -Force -ErrorAction SilentlyContinue
  }
  Cdp-Close
  Exit-TestLock
}
# W13-D: the session toast is a label, not a sentence
$appJs = Get-Content (Join-Path (Split-Path -Parent $PSScriptRoot) 'dash\www\phone\app.js') -Raw -Encoding UTF8
Check 'W13-D: the session toast reads NOT NOW + dot + SESSION ON' ($appJs.Contains("this.toast('NOT NOW " + [char]0xB7 + " SESSION ON'"))
Check 'W13-D: no phone toast text ends in a full stop' (-not [regex]::IsMatch($appJs, "toast\('[^']*\.'"))
# W14-C: the failure toasts near the deck-button refusals are caps labels, not sentences
Check 'W14-C: the debrief button toasts read OPEN ON TOP SCREEN / FAILED / NOT WHILE DRIVING / FILE GONE' ($appJs.Contains("'OPEN ON TOP SCREEN' : 'FAILED'") -and $appJs.Contains("msg = 'NOT WHILE DRIVING'") -and $appJs.Contains("msg = 'FILE GONE'") -and -not $appJs.Contains("'Not while driving'") -and -not $appJs.Contains("'File gone'"))
Write-Output ''
Write-Output "$($script:ok) passed, $($script:fail) failed"
if ($script:fail -gt 0) { exit 1 }
