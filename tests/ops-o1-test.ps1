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
  $va = Get-Content -Raw (Join-Path $root 'dash\src\vault.cs'); $pr = $va.Substring($va.IndexOf('public static string Prune()'), 2600)
  ok 'the prune: tombstones what it removes (RemoveMoment(m.Id, true) in both loops), skips items that free nothing, logs and saves only when something went' (([regex]::Matches($pr, 'RemoveMoment\(m\.Id, true\)')).Count -eq 2 -and $pr -notmatch 'RemoveMoment\(m\.Id, false\)' -and $pr -match 'if \(freed == 0\) continue;' -and $pr -match 'if \(gone == 0 && trimmed == 0\) return "nothing could go";' -and $pr -match 'if \(gone > 0\) SaveAll\(\);')
} finally {
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
"`n$($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
