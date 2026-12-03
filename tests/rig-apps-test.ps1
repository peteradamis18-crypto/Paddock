# rig-apps-test.ps1 - offline (G1, docs/rework/1000x/PLAN.md): the flag lights (SimHub + its DF-8 profile), the wheel software
# (Simucube Tuner) and the ButtKicker software (HaptiConnect) in irdash's health list and in Rig Doctor (dash\src\rigapps.cs, doctor.cs).
# A throw-away exe built from dash\src + tests\rigapps-main.cs stubs which processes run, which exes are installed and the launcher, so
# nothing ever starts, stops or touches a real app; SimHub's device settings are throw-away files in %TEMP%.
#   1. the three apps' processes and paths (the ones irdeck rigon starts)
#   2. the health list: all up, each one down, none installed, another flag profile, no DF-8 file
#   3. Rig Doctor's items: up, down, not installed, the flag profile ok / wrong / unread / only in _Backups; reasons 2-4 words
#   4. the fix: only an installed app that is down, from its known exe with rigon's arguments, nothing else
#   5. this PC's real SimHub DF-8 settings, read only
#   6. source: build.ps1 lists rigapps.cs, irdash's health calls it, the Doctor registers the checks and fixes, the paths match
#      irdeck rigon, rigapps.cs never ends, writes or changes anything
# RIG page pictures for these states: tests\rig-test.ps1 (tests\shots\rework\rig-flags-off.png and the others).
#   powershell -ExecutionPolicy Bypass -File tests\rig-apps-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$tmp = Join-Path $env:TEMP ('rigapps-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
'G1 rig apps: flag lights, wheel, ButtKicker'
try {
  Section 'build the harness'
  $csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
  $b = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
  $srcs = @([regex]::Matches($b, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) })
  $srcs += @([regex]::Matches($b, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) })
  ok '6. dash\build.ps1 names rigapps.cs' (($srcs -match 'rigapps\.cs').Count -eq 1)
  $srcs += (Join-Path $PSScriptRoot 'rigapps-main.cs')
  $exe = Join-Path $tmp 'rigapps.exe'
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.RigAppsMain "/out:$exe" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  ok "the harness (dash\src + tests\rigapps-main.cs, $($srcs.Count) files) compiles (C# 5)" (Test-Path $exe) ($cout -split "`n" | Select-String 'error' | Select-Object -First 5 | Out-String)

  # SimHub's DF-8 device settings, shaped like the real file (the LEDs block first with its own "Default Profile", then the matrix block)
  $flags = '5a6f1c2e-0d35-4b8e-9a51-55c0a1d5e088'; $other = '11111111-2222-3333-4444-555555555555'; $zero = '00000000-0000-0000-0000-000000000000'
  function Df8($active) {
    '{"InstanceId":"97cf2500-188f-4c0f-88b1-b038409258ef","Settings":{"LEDS":{"leds":{"LastGameProfiles":{},"activeProfileId":"767bca00-4ee4-4b31-a681-1a8937cad360","Profiles":[{"Name":"Default Profile","ProfileId":"767bca00-4ee4-4b31-a681-1a8937cad360"}]},' +
    '"matrix":{"LastGameProfiles":{},"LastUsedProfile":"' + $zero + '","activeProfileId":"' + $active + '","Profiles":[' +
    '{"Description":"SSG Racing 8x8 matrix, flags only.","Name":"SSG 8x8 Matrix - Flags Only","ProfileId":"' + $flags + '","GameCode":""},' +
    '{"Description":"spare","Name":"SSG 8x8 Matrix - Gear \"big\"","ProfileId":"' + $other + '","GameCode":""}]}}},"DeviceTypeName":"SSG Racing DF-8","Enabled":true}'
  }
  $fx = Join-Path $tmp 'devices'
  $put = { param($set, $dir, $text) $d = Join-Path (Join-Path $fx $set) $dir; New-Item -ItemType Directory -Force $d | Out-Null; [IO.File]::WriteAllText((Join-Path $d 'settings.json'), $text) }
  & $put 'flags-only' '_Backups' (Df8 $other)             # a backup with another profile is never read
  & $put 'flags-only' 'aaaa-other-device' '{"DeviceTypeName":"Some wheel","Settings":{}}'
  & $put 'flags-only' '97cf2500-188f-4c0f-88b1-b038409258ef' (Df8 $flags)
  & $put 'other-profile' '97cf2500' (Df8 $other)
  & $put 'zero-id' '97cf2500' (Df8 $zero)
  & $put 'backup-only' '_Backups' (Df8 $flags)
  New-Item -ItemType Directory -Force (Join-Path $fx 'none') | Out-Null

  Section '1-5. the harness'
  $real = 'C:\Program Files (x86)\SimHub\PluginsData\Common\Devices'
  $p = Start-Process -FilePath $exe -ArgumentList @("`"$fx`"", "`"$real`"", "`"$tmp\rigapps.log`"") -NoNewWindow -PassThru -Wait -RedirectStandardOutput "$tmp\out.txt" -RedirectStandardError "$tmp\err.txt"
  $out = Get-Content "$tmp\out.txt" -ErrorAction SilentlyContinue
  $out | Where-Object { $_ -notmatch 'passed, .* failed' } | ForEach-Object { $_ }
  $script:pass += @($out | Where-Object { $_ -match '^\s+ok ' }).Count; $script:fail += @($out | Where-Object { $_ -match '^\s+FAIL ' }).Count
  if (-not ($out -match 'passed, .* failed')) { ok 'the harness ran to the end' $false ((Get-Content "$tmp\err.txt" -ErrorAction SilentlyContinue | Select-Object -Last 5) -join ' ') }
  $log = if (Test-Path "$tmp\rigapps.log") { [IO.File]::ReadAllText("$tmp\rigapps.log") } else { '' }
  ok '4. every start the harness made is in the log ("rig apps: starting bk-connect (Rig Doctor)")' ($log -match 'rig apps: starting bk-connect \(Rig Doctor\)' -and $log -match 'starting sc-tuner' -and $log -match 'starting SimHubWPF')

  Section '6. source'
  $ra = [IO.File]::ReadAllText((Join-Path $root 'dash\src\rigapps.cs'))
  $doc = [IO.File]::ReadAllText((Join-Path $root 'dash\src\doctor.cs'))
  $ird = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
  $ideck = [IO.File]::ReadAllText((Join-Path $root 'src\irdeck.cs'))
  $code = [regex]::Replace($ra, '(?m)//.*$', '')
  ok '6. irdash''s health list adds the three (RigApps.HealthJson inside Watch.Json)' ($ird -match 'RigApps\.HealthJson\(sb\)')
  ok '6. the Doctor registers simhub, simhub_profile, wheel, bk' ($doc -match 'Reg\("simhub", "Flag lights \(SimHub\)"' -and $doc -match 'Reg\("simhub_profile", "Flag profile"' -and $doc -match 'Reg\("wheel", "Wheel \(Simucube Tuner\)"' -and $doc -match 'Reg\("bk", "ButtKicker \(HaptiConnect\)"')
  ok '6. the Doctor''s fixes for them are StartIfDown only; the flag profile has no fix' ($doc -match 'fixes\["simhub"\][^\r\n]*RigApps\.StartIfDown\("simhub"' -and $doc -match 'fixes\["wheel"\][^\r\n]*RigApps\.StartIfDown\("wheel"' -and $doc -match 'fixes\["bk"\][^\r\n]*RigApps\.StartIfDown\("bk"' -and $doc -notmatch 'fixes\["simhub_profile"\]')
  ok '6. the paths and arguments are the ones irdeck rigon starts' ($ideck.Contains('StartApp("sc-tuner", @"C:\Program Files\SimucubeTuner\sc-tuner.exe", false, "--tray")') -and $ideck.Contains('StartApp("bk-connect", @"C:\Program Files\ButtKicker\connect\bk-connect.exe", false, "--minimized")') -and $ideck.Contains('StartApp("SimHubWPF", @"C:\Program Files (x86)\SimHub\SimHubWPF.exe", false, null)') -and
    $ra.Contains('Proc = "sc-tuner", Exe = @"C:\Program Files\SimucubeTuner\sc-tuner.exe", Args = "--tray"') -and $ra.Contains('Proc = "bk-connect", Exe = @"C:\Program Files\ButtKicker\connect\bk-connect.exe", Args = "--minimized"') -and $ra.Contains('Proc = "SimHubWPF", Exe = @"C:\Program Files (x86)\SimHub\SimHubWPF.exe", Args = ""'))
  ok '6. rigapps.cs never ends, closes, writes or downloads anything' ($code -notmatch 'Kill\(|CloseMainWindow|WriteAll|File\.Write|File\.Copy|File\.Delete|Directory\.Delete|WebClient|HttpWebRequest|Registry')
  ok '6. rigapps.cs reads SimHub''s file shared (FileShare.ReadWrite | Delete), read access only' ($code -match 'FileAccess\.Read, FileShare\.ReadWrite \| FileShare\.Delete' -and $code -notmatch 'FileAccess\.(Write|ReadWrite)')
  ok '6. C# 5 only in rigapps.cs (no $"", ?., nameof, =>-bodied members, out var)' ($code -notmatch '\$"|\?\.|nameof\(|\)\s*=>|out var ')
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"$($script:pass) passed, $($script:fail) failed."
if ($script:fail -gt 0 -or $script:pass -eq 0) { exit 1 }
