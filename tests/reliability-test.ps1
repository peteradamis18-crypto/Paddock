# reliability-test.ps1 - offline pressure test for Auto-Audio Sync & Truthful Health Checks
# Safe to run ANYTIME (even while iRacingSim64DX11 is running): uses only %TEMP% copies and test seams,
# never restarts any process, never writes live app.ini or user.config, and compiles ONLY to %TEMP%.
#   powershell -ExecutionPolicy Bypass -File tests\reliability-test.ps1
$ErrorActionPreference = 'Stop'
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') {
  if ($cond) { $script:pass++; Write-Output "  ok   $what" }
  else { $script:fail++; Write-Output "  FAIL $what $why" }
}

$tmp = Join-Path $env:TEMP ('paddock-rel-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
Write-Output 'Paddock Reliability: Auto-Audio Sync & Truthful Health Checks'

try {
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $speech = Join-Path $env:WINDIR 'Microsoft.NET\assembly\GAC_MSIL\System.Speech\v4.0_4.0.0.0__31bf3856ad364e35\System.Speech.dll'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw

  $srcList = New-Object System.Collections.Generic.List[string]
  $seen = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
  foreach ($m in [regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"')) {
    if ($m.Groups[1].Value -ieq 'probe.cs') { continue }
    $p = Join-Path $root ('dash\src\' + $m.Groups[1].Value)
    if ($seen.Add($p)) { $srcList.Add($p) }
  }
  foreach ($m in [regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"')) {
    $p = Join-Path $root ('src\' + $m.Groups[1].Value)
    if ($seen.Add($p)) { $srcList.Add($p) }
  }
  $audioCs = Join-Path $root 'dash\src\audiosync.cs'
  if ($seen.Add($audioCs)) { $srcList.Add($audioCs) }
  $srcs = $srcList.ToArray()

  Write-Output '1. Compile full irdash sources + audiosync.cs into %TEMP%\paddock_rel_test.exe (C# 5)'
  $fullOut = Join-Path $env:TEMP 'paddock_rel_test.exe'
  if (Test-Path $fullOut) { Remove-Item $fullOut -Force -ErrorAction SilentlyContinue }
  $cout1 = & $csc /nologo /target:winexe /optimize+ /platform:anycpu "/out:$fullOut" `
    /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll "/r:$speech" `
    @srcs 2>&1 | Out-String
  $rc1 = $LASTEXITCODE
  ok "full compile ($($srcs.Count) files -> %TEMP%\paddock_rel_test.exe) succeeds with 0 errors" ($rc1 -eq 0 -and (Test-Path $fullOut)) (($cout1 -split "`n" | Select-String 'error' | Select-Object -First 8) -join '; ')

  Write-Output '2. Build & run offline reliability harness'
  $mainCs = Join-Path $tmp 'ReliabilityMain.cs'
  @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Web.Script.Serialization;

namespace IRDash
{
    static class ReliabilityMain
    {
        static int pass, fail;
        static void Ok(string what, bool cond, string why)
        {
            if (cond) { pass++; Console.WriteLine("  ok   " + what); }
            else { fail++; Console.WriteLine("  FAIL " + what + (string.IsNullOrEmpty(why) ? "" : " (" + why + ")")); }
        }

        static Dictionary<string, Dictionary<string, object>> ParseGates(string json, out Dictionary<string, object> root)
        {
            root = (Dictionary<string, object>)new JavaScriptSerializer().DeserializeObject(json);
            var map = new Dictionary<string, Dictionary<string, object>>();
            foreach (object o in (object[])root["checks"])
            {
                var g = (Dictionary<string, object>)o;
                map[(string)g["id"]] = g;
            }
            return map;
        }

        static string S(Dictionary<string, object> d, string k)
        {
            object v;
            return d != null && d.TryGetValue(k, out v) ? Convert.ToString(v) : "";
        }

        static int Main(string[] args)
        {
            string dir = args[0];
            Log.FilePath = Path.Combine(dir, "rel.log");

            string deadRealtek = "{0.0.0.00000000}.{9b3b0607-1111-2222-3333-444444444444}";
            string airPodsPro  = "{0.0.0.00000000}.{48b75d52-3c5e-4694-ad34-ab72a2ef5063}";
            string airPodsMax  = "{0.0.0.00000000}.{db162327-c74c-442b-8e83-cf3ce72f3902}";
            string airPodsMaxShortUpper = "{DB162327-C74C-442B-8E83-CF3CE72F3902}";

            string ccFile = Path.Combine(dir, "user.config");
            string iniFile = Path.Combine(dir, "app.ini");
            string shLog = Path.Combine(dir, "SimHub.txt");

            // Base CrewChief user.config with dead Realtek GUID
            string ccTemplate =
                "<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n" +
                "<configuration>\r\n" +
                "  <userSettings>\r\n" +
                "    <CrewChiefV4.Properties.Settings>\r\n" +
                "      <setting name=\"PERSONALISATION_NAME\" serializeAs=\"String\">\r\n" +
                "        <value>Peter</value>\r\n" +
                "      </setting>\r\n" +
                "      <setting name=\"NAUDIO_DEVICE_GUID_BACKGROUND\" serializeAs=\"String\">\r\n" +
                "        <value>{0}</value>\r\n" +
                "      </setting>\r\n" +
                "      <setting name=\"NAUDIO_DEVICE_GUID_MESSAGES\" serializeAs=\"String\">\r\n" +
                "        <value>{0}</value>\r\n" +
                "      </setting>\r\n" +
                "    </CrewChiefV4.Properties.Settings>\r\n" +
                "  </userSettings>\r\n" +
                "</configuration>\r\n";

            File.WriteAllText(ccFile, string.Format(ccTemplate, deadRealtek), new UTF8Encoding(false));

            string iniTemplate =
                "[Audio]\r\n" +
                "devLFEAPI=1                             \t; 0 = None, 1 = DirectSound\r\n" +
                "devLFEDefault=0                         \t; 0 = use specified device\r\n" +
                "devLFEId={664C8A69-ECED-4A02-8FEF-0D03D94CED9D}\t; ButtKicker\r\n" +
                "devSPCCDefault=1                        \t; 1 = use default device\r\n" +
                "devSPCCId={48B75D52-3C5E-4694-AD34-AB72A2EF5063}\t; Spotter\r\n" +
                "devSpeakerDefault=0                     \t; 0 = use specified device\r\n" +
                "devSpeakerId={9B3B0607-1111-2222-3333-444444444444}\t; Dead Realtek\r\n" +
                "devVoiceChatDefault=0                   \t; 0 = use specified device\r\n" +
                "devVoiceChatId={48B75D52-3C5E-4694-AD34-AB72A2EF5063}\t; AirPods Pro\r\n" +
                "[SPCC]\r\n" +
                "reportIncidentsEnabled=1                \t; Keep untouched\r\n";

            File.WriteAllText(iniFile, iniTemplate, Encoding.GetEncoding(28591));

            DateTime fakeNow = new DateTime(2027, 1, 1, 15, 0, 0, DateTimeKind.Local);
            string activeDef = airPodsPro;
            string activeName = "Headphones (AirPods Pro 2)";
            HashSet<string> activeSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { airPodsPro, airPodsMax };
            bool simRunning = true;
            bool ccRunning = true;
            bool shRunning = true;
            bool scRunning = true;
            bool scUsb = true;
            bool snRunning = true;
            double freeGb = 180.0;

            AudioSync.TestDefaultId = delegate { return activeDef; };
            AudioSync.TestDefaultName = delegate { return activeName; };
            AudioSync.TestActiveIds = delegate { return activeSet; };
            AudioSync.TestCrewChiefConfig = ccFile;
            AudioSync.TestAppIni = iniFile;
            AudioSync.TestSimRunning = delegate { return simRunning; };
            AudioSync.TestSimHubLog = shLog;
            AudioSync.TestNow = delegate { return fakeNow; };
            AudioSync.TestDiskFreeGb = delegate { return freeGb; };
            AudioSync.TestSimucubeUsb = delegate { return scUsb; };
            AudioSync.TestProcRunning = delegate (string p)
            {
                if (string.Equals(p, "CrewChiefV4", StringComparison.OrdinalIgnoreCase)) return ccRunning;
                if (string.Equals(p, "SimHubWPF", StringComparison.OrdinalIgnoreCase)) return shRunning;
                if (string.Equals(p, "sc-tuner", StringComparison.OrdinalIgnoreCase)) return scRunning;
                if (string.Equals(p, "cockpit_v2", StringComparison.OrdinalIgnoreCase)) return snRunning;
                return false;
            };
            RigApps.Running = delegate (string proc, double age) { return AudioSync.TestProcRunning(proc); };
            RigApps.Installed = delegate (string exe) { return true; };

            // Healthy SimHub log initially
            File.WriteAllText(shLog,
                "[2027-01-01 14:00:00,100] INFO - License status : Free\r\n" +
                "[2027-01-01 14:59:50,100] INFO - New fuel stat aggregated 0.08/lap\r\n",
                Encoding.UTF8);

            // ---- Test A: Dead Realtek GUID detected as dead audio device (NOT green) ----
            string cfgGuid, defGuid, reason; bool isAct, matchesDef;
            bool ccOk = AudioSync.InspectCrewChiefAudio(out cfgGuid, out defGuid, out isAct, out matchesDef, out reason);
            Ok("A1. Dead Realtek GUID -> InspectCrewChiefAudio returns false, !isActive, reason='dead audio device'",
                !ccOk && !isAct && !matchesDef && reason == "dead audio device",
                "ok=" + ccOk + " active=" + isAct + " match=" + matchesDef + " reason=" + reason);

            Dictionary<string, object> pfRoot;
            var gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("A2. Preflight spotter_audio is 'fail' (not green) when CrewChief pinned to dead GUID",
                S(gates["spotter_audio"], "state") == "fail" && S(gates["spotter_audio"], "detail") == "dead audio device",
                "state=" + S(gates["spotter_audio"], "state") + " detail=" + S(gates["spotter_audio"], "detail"));
            Ok("A3. Preflight iracing_audio is 'fail' when Speaker pinned to dead GUID",
                S(gates["iracing_audio"], "state") == "fail" && S(gates["iracing_audio"], "detail").IndexOf("dead", StringComparison.OrdinalIgnoreCase) >= 0,
                "state=" + S(gates["iracing_audio"], "state") + " detail=" + S(gates["iracing_audio"], "detail"));

            // ---- Test B: Headset Swap (AirPods Pro -> AirPods Max) ----
            File.WriteAllText(ccFile, string.Format(ccTemplate, airPodsPro), new UTF8Encoding(false));
            activeDef = airPodsMax;
            activeName = "Headphones (AirPods Max)";
            ccOk = AudioSync.InspectCrewChiefAudio(out cfgGuid, out defGuid, out isAct, out matchesDef, out reason);
            Ok("B1. Headset swap Pro -> Max -> InspectCrewChiefAudio detects 'wrong headset' (active=true, match=false)",
                !ccOk && isAct && !matchesDef && reason == "wrong headset",
                "ok=" + ccOk + " active=" + isAct + " match=" + matchesDef + " reason=" + reason);

            // Running gate: refuses while CrewChiefV4 is running
            ccRunning = true;
            string ccDetail;
            bool syncWhileUp = AudioSync.SyncCrewChiefAudio(out ccDetail);
            Ok("B2. SyncCrewChiefAudio refuses to write while CrewChiefV4 is running",
                !syncWhileUp && ccDetail.IndexOf("refused", StringComparison.OrdinalIgnoreCase) >= 0,
                "ret=" + syncWhileUp + " detail=" + ccDetail);

            // Stop CrewChief -> atomic rewrite of BOTH MESSAGES & BACKGROUND
            ccRunning = false;
            bool syncedCc = AudioSync.SyncCrewChiefAudio(out ccDetail);
            string ccAfter = File.ReadAllText(ccFile, Encoding.UTF8);
            bool bothRewritten = ccAfter.IndexOf("<setting name=\"NAUDIO_DEVICE_GUID_MESSAGES\" serializeAs=\"String\">\r\n        <value>" + airPodsMax + "</value>", StringComparison.OrdinalIgnoreCase) >= 0
                              && ccAfter.IndexOf("<setting name=\"NAUDIO_DEVICE_GUID_BACKGROUND\" serializeAs=\"String\">\r\n        <value>" + airPodsMax + "</value>", StringComparison.OrdinalIgnoreCase) >= 0
                              && ccAfter.IndexOf("<value>Peter</value>", StringComparison.Ordinal) >= 0;
            Ok("B3. SyncCrewChiefAudio atomically rewrites MESSAGES & BACKGROUND to AirPods Max while keeping other settings",
                syncedCc && bothRewritten,
                "ret=" + syncedCc + " detail=" + ccDetail);

            ccOk = AudioSync.InspectCrewChiefAudio(out cfgGuid, out defGuid, out isAct, out matchesDef, out reason);
            Ok("B4. Re-inspect after SyncCrewChiefAudio returns ok (active=true, matchesDefault=true)",
                ccOk && isAct && matchesDef && reason == "ok",
                "ok=" + ccOk + " active=" + isAct + " match=" + matchesDef + " reason=" + reason);

            // ---- Test C: iRacing app.ini Hard Safety Gate & Sync ----
            bool allDef; string badDet;
            bool irOk = AudioSync.InspectIracingAudio(out allDef, out badDet);
            Ok("C1. InspectIracingAudio detects non-default / dead speaker device before sync",
                !irOk && !allDef && badDet.IndexOf("Speaker dead device", StringComparison.OrdinalIgnoreCase) >= 0,
                "ok=" + irOk + " allDef=" + allDef + " detail=" + badDet);

            string beforeIni = File.ReadAllText(iniFile, Encoding.GetEncoding(28591));
            simRunning = true;
            string iniDetail;
            bool refusedSim = AudioSync.SyncIracingAudio(out iniDetail);
            string afterRefuseIni = File.ReadAllText(iniFile, Encoding.GetEncoding(28591));
            Ok("C2. SyncIracingAudio REFUSES to write when TestSimRunning = true (byte-for-byte unchanged)",
                !refusedSim && beforeIni == afterRefuseIni && iniDetail.IndexOf("refused", StringComparison.OrdinalIgnoreCase) >= 0,
                "ret=" + refusedSim + " detail=" + iniDetail);

            simRunning = false;
            bool syncedIni = AudioSync.SyncIracingAudio(out iniDetail);
            string afterSyncIni = File.ReadAllText(iniFile, Encoding.GetEncoding(28591));
            bool iniFieldsOk = afterSyncIni.Contains("devSpeakerDefault=1")
                            && afterSyncIni.Contains("devSPCCDefault=1")
                            && afterSyncIni.Contains("devVoiceChatDefault=1")
                            && afterSyncIni.Contains("devSpeakerId=" + airPodsMaxShortUpper)
                            && afterSyncIni.Contains("devSPCCId=" + airPodsMaxShortUpper)
                            && afterSyncIni.Contains("devVoiceChatId=" + airPodsMaxShortUpper)
                            && afterSyncIni.Contains("devLFEDefault=0")
                            && afterSyncIni.Contains("reportIncidentsEnabled=1");
            Ok("C3. SyncIracingAudio atomically sets Speaker/SPCC/VoiceChat Default=1 & updates GUIDs when sim stopped (LFE & [SPCC] untouched)",
                syncedIni && iniFieldsOk,
                "ret=" + syncedIni + " detail=" + iniDetail);

            irOk = AudioSync.InspectIracingAudio(out allDef, out badDet);
            Ok("C4. Re-inspect app.ini returns ok & allDefault=true",
                irOk && allDef,
                "ok=" + irOk + " allDef=" + allDef + " detail=" + badDet);

            // ---- Test D: SimHub COM10 Timeout & Pipe Error Detection + RigApps.Of ----
            File.WriteAllText(shLog,
                "[2027-01-01 14:00:00,100] INFO - License status : Free\r\n" +
                "[2027-01-01 14:59:42,201] ERROR - Could not read informations from standard device on port COM10 'NoResponse' The semaphore timeout period has expired.\r\n",
                Encoding.UTF8);

            string shErr, shLic;
            bool hasErr = AudioSync.InspectSimHubLog(out shErr, out shLic);
            Ok("D1. SimHub COM10 timeout 18 s ago caught (not green) and license='Free'",
                hasErr && shErr.IndexOf("COM10", StringComparison.OrdinalIgnoreCase) >= 0 && shLic == "Free",
                "hasErr=" + hasErr + " why=" + shErr + " lic=" + shLic);

            RigApps.Look shLook = RigApps.Of(RigApps.Find("simhub"), 0);
            Ok("D2. RigApps.Of(simhub) reports State='error' (NEVER lies green when COM10 timing out)",
                shLook.State == "error" && shLook.Why.IndexOf("COM10", StringComparison.OrdinalIgnoreCase) >= 0,
                "state=" + shLook.State + " why=" + shLook.Why);

            gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("D3. Preflight simhub_dv8 reports 'fail' + license='Free'",
                S(gates["simhub_dv8"], "state") == "fail" && S(gates["simhub_dv8"], "license") == "Free",
                "state=" + S(gates["simhub_dv8"], "state") + " lic=" + S(gates["simhub_dv8"], "license"));

            // Pipe error 30 s ago
            File.WriteAllText(shLog,
                "[2027-01-01 14:00:00,100] INFO - License status : Licensed\r\n" +
                "[2027-01-01 14:59:30,350] ERROR - SimHub.BitmapDisplay.Core.PipeServerBaseRemoteException: VOCORE USB connection lost\r\n",
                Encoding.UTF8);
            hasErr = AudioSync.InspectSimHubLog(out shErr, out shLic);
            Ok("D4. SimHub Pipe error 30 s ago caught and license='Licensed'",
                hasErr && shErr.IndexOf("pipe", StringComparison.OrdinalIgnoreCase) >= 0 && shLic == "Licensed",
                "hasErr=" + hasErr + " why=" + shErr + " lic=" + shLic);

            // Stale error 5 minutes ago (> 90 s) -> healthy green!
            File.WriteAllText(shLog,
                "[2027-01-01 14:00:00,100] INFO - License status : Licensed\r\n" +
                "[2027-01-01 14:55:00,201] ERROR - Could not read informations from standard device on port COM10 'NoResponse' The semaphore timeout period has expired.\r\n" +
                "[2027-01-01 14:59:55,000] INFO - New fuel stat aggregated 0.08/lap\r\n",
                Encoding.UTF8);
            hasErr = AudioSync.SimHubHasRecentUsbErrors(out shErr);
            shLook = RigApps.Of(RigApps.Find("simhub"), 0);
            Ok("D5. Stale COM10 error (> 90 s ago) clears -> SimHubHasRecentUsbErrors=false & RigApps.Of state='ok'",
                !hasErr && shLook.State == "ok",
                "hasErr=" + hasErr + " state=" + shLook.State);

            // ---- Test E: Disk Space Thresholds & All-Green Preflight ----
            ccRunning = true;
            freeGb = 150.0;
            gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("E1. Disk >= 120 GB -> 'ok' and all 6 gates green -> overall status='ok'",
                S(gates["disk"], "state") == "ok" && S(pfRoot, "status") == "ok" && S(pfRoot, "failCount") == "0",
                "disk=" + S(gates["disk"], "state") + " overall=" + S(pfRoot, "status"));

            freeGb = 95.0;
            gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("E2. Disk 80..120 GB (95 GB) -> 'warn'",
                S(gates["disk"], "state") == "warn" && S(pfRoot, "status") == "warn",
                "disk=" + S(gates["disk"], "state") + " overall=" + S(pfRoot, "status"));

            freeGb = 55.0;
            gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("E3. Disk < 80 GB (55 GB) -> 'fail'",
                S(gates["disk"], "state") == "fail" && S(pfRoot, "status") == "fail",
                "disk=" + S(gates["disk"], "state") + " overall=" + S(pfRoot, "status"));

            // Simucube USB missing -> fail even if sc-tuner is running
            freeGb = 150.0; scUsb = false;
            gates = ParseGates(AudioSync.PreflightJson(), out pfRoot);
            Ok("E4. Simucube sc-tuner running but USB VID_16D0 missing -> 'fail'",
                S(gates["simucube"], "state") == "fail",
                "state=" + S(gates["simucube"], "state") + " detail=" + S(gates["simucube"], "detail"));

            // ---- Test F: Radio Check 400 ms WAV Synthesis ----
            byte[] wav = AudioSync.BuildRadioCheckWav();
            bool wavOk = wav != null && wav.Length == 44 + (44100 * 400 / 1000) * 2
                      && Encoding.ASCII.GetString(wav, 0, 4) == "RIFF"
                      && Encoding.ASCII.GetString(wav, 8, 4) == "WAVE";
            Ok("F1. BuildRadioCheckWav produces valid 400 ms 44.1 kHz 16-bit mono PCM WAV in memory (" + (wav == null ? 0 : wav.Length) + " bytes)",
                wavOk, "");

            // ---- Test G: Live Core Audio COM Interop (Read-Only, < 50 ms) ----
            AudioSync.TestDefaultId = null;
            AudioSync.TestDefaultName = null;
            AudioSync.TestActiveIds = null;
            Stopwatch sw = Stopwatch.StartNew();
            string liveId, liveGuid, liveName;
            bool gotDef = AudioSync.GetDefaultPlaybackDevice(out liveId, out liveGuid, out liveName);
            HashSet<string> liveAct = AudioSync.GetActivePlaybackDeviceIds();
            sw.Stop();
            Console.WriteLine("  info live Core Audio (" + sw.ElapsedMilliseconds + " ms): default=" + liveName + " " + liveGuid + ", active=" + liveAct.Count);
            Ok("G1. Live Windows Core Audio COM query succeeds fast (" + sw.ElapsedMilliseconds + " ms) with active endpoints",
                gotDef && liveId.Length > 0 && liveGuid.Length > 0 && liveAct.Count > 0 && sw.ElapsedMilliseconds < 250,
                "gotDef=" + gotDef + " active=" + liveAct.Count + " ms=" + sw.ElapsedMilliseconds);

            // Handles check
            Ok("H1. AudioSync.Handles recognizes 'preflight' and 'audiosync' only",
                AudioSync.Handles("preflight") && AudioSync.Handles("audiosync") && !AudioSync.Handles("other"), "");

            Log.Flush(1000);
            Console.WriteLine(pass + " passed, " + fail + " failed.");
            return fail;
        }
    }
}
'@ | Set-Content -Encoding UTF8 $mainCs

  $hExe = Join-Path $tmp 'reliability-harness.exe'
  $hSrcs = @($srcs) + @($mainCs)
  $cout2 = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.ReliabilityMain "/out:$hExe" `
    /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll "/r:$speech" `
    @hSrcs 2>&1 | Out-String
  $rc2 = $LASTEXITCODE
  ok "reliability harness compiles (C# 5)" ($rc2 -eq 0 -and (Test-Path $hExe)) (($cout2 -split "`n" | Select-String 'error' | Select-Object -First 8) -join '; ')

  if (Test-Path $hExe) {
    $p = Start-Process -FilePath $hExe -ArgumentList @("`"$tmp`"") -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt"
    $out = Get-Content "$tmp\out.txt" -ErrorAction SilentlyContinue
    $out | Where-Object { $_ -notmatch 'passed, .* failed' } | ForEach-Object { Write-Output $_ }
    $script:pass += @($out | Where-Object { $_ -match '^\s+ok ' }).Count
    $script:fail += @($out | Where-Object { $_ -match '^\s+FAIL ' }).Count
    if (-not ($out -match 'passed, .* failed')) {
      ok 'reliability harness ran to completion' $false ((Get-Content "$tmp\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 8) -join ' ')
    }
  }

  Write-Output '3. Static C# 5 & rig-apps-test contract checks'
  foreach ($rel in @('dash\src\audiosync.cs', 'dash\src\spotterguard.cs', 'dash\src\rigapps.cs')) {
    $raw = [IO.File]::ReadAllText((Join-Path $root $rel))
    $code = [regex]::Replace($raw, '(?m)//.*$', '')
    ok "C# 5 syntax clean in $rel" ($code -notmatch '\$"|\?\.|nameof\(|\)\s*=>|out var ')
  }
  $raCode = [regex]::Replace([IO.File]::ReadAllText((Join-Path $root 'dash\src\rigapps.cs')), '(?m)//.*$', '')
  ok 'rigapps.cs still satisfies rig-apps-test.ps1 read-only contract' (
    $raCode -notmatch 'Kill\(|CloseMainWindow|WriteAll|File\.Write|File\.Copy|File\.Delete|Directory\.Delete|WebClient|HttpWebRequest|Registry' -and
    $raCode -match 'FileAccess\.Read, FileShare\.ReadWrite \| FileShare\.Delete' -and
    $raCode -notmatch 'FileAccess\.(Write|ReadWrite)'
  )
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output "$($script:pass) passed, $($script:fail) failed."
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
