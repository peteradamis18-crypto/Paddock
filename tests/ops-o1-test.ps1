# ops-o1-test.ps1 - offline (card O1, operations from the logs): the recorder drops a blip before the video join, the vault prune does not
# churn (the budget counts only what may go, one log line only when something went, a pruned item is never put back), and the night
# check's recorder answer. A throw-away exe built from dash\src (the build.ps1 list) + tests\ops-o1-main.cs runs in a scratch folder.
# Nothing touches irdash, Peter's vault or any app.   powershell -ExecutionPolicy Bypass -File tests\ops-o1-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
$tmp = Join-Path $env:TEMP ('ops-o1-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$buildList = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
$srcs = @([regex]::Matches($buildList, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) }) +
        @([regex]::Matches($buildList, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) }) +
        @((Join-Path $PSScriptRoot 'ops-o1-main.cs'))
$harness = Join-Path $tmp 'ops-o1.exe'

'O1 operations from the logs: blips, the vault prune, the night check''s recorder answer'
try {
  Assert-RigFree -Where '1. compile'
  'Section 1. the harness'
  $cout = & $csc /nologo /target:exe /platform:anycpu /main:IRDash.OpsO1Main "/out:$harness" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  ok 'the harness (dash\src + tests\ops-o1-main.cs) compiles' (Test-Path $harness) ($cout | Select-String 'error' | Out-String)
  if (-not (Test-Path $harness)) { throw 'no harness' }

  Assert-RigFree -Where '2. run'
  'Section 2. blips, the prune, the night check (one run)'
  $scr = Join-Path $tmp 'scratch'; New-Item -ItemType Directory -Force $scr | Out-Null
  $lines = & $harness $scr
  foreach ($l in $lines) { if ($l -match '^ok (.*)') { ok $Matches[1] $true } elseif ($l -match '^FAIL (.*)') { ok $Matches[1] $false } }
  ok 'the harness ran to the end' ($lines -contains 'DONE')

  Assert-RigFree -Where '3. source'
  'Section 3. source checks'
  $rec = Get-Content -Raw (Join-Path $root 'dash\src\recorder.cs')
  $fs = $rec.Substring($rec.IndexOf('static void FinishSession(RecSess s, bool waitVideo)'))
  ok 'the blip is dropped in FinishSession after the clips of it are cut and before the concat list and ffmpeg (the join)' ($fs.IndexOf('if (DropBlip(s)) return;') -gt 0 -and $fs.IndexOf('if (DropBlip(s)) return;') -lt $fs.IndexOf('File.WriteAllText(lst') -and $fs.IndexOf('if (DropBlip(s)) return;') -lt $fs.IndexOf('RunTool(FfmpegPath') -and $fs.IndexOf('a lap or incident clip') -lt $fs.IndexOf('if (DropBlip(s)) return;'))
  ok 'W45-B: the "recorder: session <id> started (...)" line ends with " at " + local HH:mm:ss (the id stays UTC)' ($rec -match 'Log\.W\("recorder: session " \+ s\.Id \+ " started \([^\r\n]*\) at " \+ DateTime\.Now\.ToString\("HH:mm:ss", Inv\)\);')
  ok 'W45-A: the tracker sets LeftPits when OnPitRoad is false, a new session starts false, and the begun sidecar carries leftPits' ($rec -match 'if \(!pit && surf != 1\) \{ lock \(gate\) \{ if \(openSess != null\) openSess\.LeftPits = true;' -and $rec -match 's\.LeftPits = false;' -and $rec -match '\\"leftPits\\":')
  $va = Get-Content -Raw (Join-Path $root 'dash\src\vault.cs'); $pr = $va.Substring($va.IndexOf('public static string Prune()'), 3600)
  ok 'the prune: tombstones what it removes (RemoveMoment(m.Id, true) in both loops), skips items that free nothing, logs and saves only when something went' (([regex]::Matches($pr, 'RemoveMoment\(m\.Id, true\)')).Count -eq 2 -and $pr -notmatch 'RemoveMoment\(m\.Id, false\)' -and $pr -match 'if \(freed == 0\) continue;' -and $pr -match 'if \(gone == 0 && trimmed == 0\)\s*\{[^}]*StuckOnce\(' -and $pr -match 'return "nothing could go";' -and $pr -match 'if \(gone > 0\) SaveAll\(\);')
  # S2 (findings-pass-5 items 5 and 12)
  ok 'S2: the prune skips what may not go (MayGo: keepers and the last 7 days), clears the stuck word when it fits or frees, logs a stuck run once (StuckOnce)' ($pr -match 'if \(!MayGo\(m\.Keeper, m\.Ts, now\)\) continue;' -and $pr -match 'if \(removable <= budget\) \{ pruneStuck = ""; return "within the budget"; \}' -and $pr -match 'pruneStuck = "";\s*string msg' -and $pr -notmatch 'if \(m\.Keeper\) continue;')
  ok 'S2: the budget counts only what may go (RemovableBytes and UnkeptClipBytes through MayGo); TrimClips skips a clip under 7 days old before anything else' ($va -match 'if \(MayGo\(m\.Keeper, m\.Ts, now\)\) n \+= MomentBytes\(m\);' -and $rec -match 'if \(Vault\.MayGo\(c\.Keep \|\| c\.Pb, c\.LapStartMs, now\)\) n \+= c\.Size;' -and $rec -match 'if \(!Vault\.MayGo\(c\.Keep \|\| c\.Pb, c\.LapStartMs, now\)\) continue;')
  $ra = Get-Content -Raw (Join-Path $root 'dash\src\recaudio.cs')
  ok 'S2: the sound line is logged once per run with the longest source (CapturedSec), not the sum of both' (([regex]::Matches($ra, 'sound stopped \(')).Count -eq 1 -and $ra -match 'CapturedSec\(per, runFrames\)')
  $ir = Get-Content -Raw (Join-Path $root 'dash\src\irdash.cs'); $ot = $ir.Substring($ir.IndexOf('static void OverTaskbar('), 1800)
  ok 'S2: no taskbar window lines (marked full screen, above the taskbar, back to normal); a failure still logs' ($ot -notmatch 'Log\.W\("marked ' -and $ot -notmatch 'above the taskbar while driving"' -and $ot -notmatch 'back to normal \(out of the car\)' -and $ot -match 'Log\.W\("taskbar: " \+ ex\.Message\)')
  $acr = Get-Content -Raw (Join-Path $root 'dash\src\acrules.cs')
  ok 'S2: an AC auto look logs its timing only when slow (the change itself has its own ac auto line)' ($acr -match 'if \(verb != "auto"\) return true;\s*return wallSec >= 15;')
  $gm = Get-Content -Raw (Join-Path $root 'dash\src\gpsmap.cs'); $ba = $gm.Substring($gm.IndexOf('public static void BuildAllGps('), 2400)
  ok 'S2: gpsmap skips a track whose telemetry has not changed since its last "no clean full lap" (gps-none.txt) and writes the file only when something changed' ($ba -match 'GpsNoneRead\(noneFile\)' -and $ba -match 'if \(!GpsWorthTrying\(none, kv\.Key, sig\)\) continue;' -and $ba -match 'else none\[kv\.Key\] = sig;' -and $ba -match 'if \(noneChanged\) GpsNoneWrite\(noneFile, none\);' -and $ba.IndexOf('GpsWorthTrying') -lt $ba.IndexOf('BuildGps('))
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"`n$($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
