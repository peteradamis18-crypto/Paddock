# review-last-test.ps1 - offline (card P3, findings-pass-3 item 1): which drive REVIEW's id=last, the deck's REVIEW screen (the same
# /api/review?id=last) and RIG's LAST RACE open on. On 3 Dec 2026 all three opened on the abandoned 20:54 Virginia restart instead of
# Peter's Lime Rock race (20:13, P11). The shapes are the real lap-store caches of that night (tests\fixtures\review\last).
#   1. tonight's folder: id=last = the Lime Rock race; Review.Abandoned flags the 20:54 file and not the race
#   2. a 2-lap try after the race: still the race (3 laps or more from the 24 h before the newest wins)
#   3. a 2-lap try two days later: the try;  4. only restarts: the newest with a lap;  5. a newer file not worked out: pending;  6. empty
#   7. perf: LastRow and LastSession pass over reports under 180 s
#   8. P4 (findings-pass-4 item 2): the 20:54 report ran 213 s: LastRow follows Review.Last (the 20:13 race); a Race row with <= 1 lap
#      does not count
#   8. source: LastJob builds what Last picks; the engine never takes lap 1 as the subject when a flying lap has a trace
# A throw-away exe built from dash\src (the build.ps1 list) + tests\review-last-main.cs. Nothing touches irdash, any app or telemetry.
#   powershell -ExecutionPolicy Bypass -File tests\review-last-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$env:PADDOCK_TEST = '1'
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
$tmp = Join-Path $env:TEMP ('review-last-' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force $tmp | Out-Null
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$buildList = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
$srcs = @([regex]::Matches($buildList, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) }) +
        @([regex]::Matches($buildList, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) }) +
        @((Join-Path $PSScriptRoot 'review-last-main.cs'))
$harness = Join-Path $tmp 'review-last.exe'

'P3: the last drive (REVIEW id=last, the deck''s REVIEW, RIG''s LAST RACE)'
try {
  Assert-RigFree -Where '0. compile'
  $cout = & $csc /nologo /target:exe /optimize+ /platform:anycpu /main:IRDash.ReviewLastMain "/out:$harness" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll @srcs 2>&1 | Out-String
  ok '0. the harness (dash\src + tests\review-last-main.cs) compiles' (Test-Path $harness) $cout
  if (-not (Test-Path $harness)) { throw 'no harness' }

  Assert-RigFree -Where '1-7. Last'
  $p = New-Object Diagnostics.ProcessStartInfo $harness
  $p.Arguments = '"' + (Join-Path $root 'tests\fixtures\review\last') + '" "' + $tmp + '"'
  $p.UseShellExecute = $false; $p.RedirectStandardOutput = $true; $p.CreateNoWindow = $true
  $p.EnvironmentVariables['PADDOCK_TEST'] = '1'
  $pr = [Diagnostics.Process]::Start($p); try { $pr.PriorityClass = 'BelowNormal' } catch { }
  $out = $pr.StandardOutput.ReadToEnd(); $pr.WaitForExit()
  $done = $false
  foreach ($l in ($out -split "`r?`n")) {
    if ($l -match '^ok (.*)') { ok $Matches[1] $true }
    elseif ($l -match '^FAIL (.*)') { ok $Matches[1] $false }
    elseif ($l -eq 'DONE') { $done = $true }
    elseif ($l.Trim().Length -gt 0) { "  .. $l" }
  }
  ok '1-7. the harness ran to the end' $done

  Assert-RigFree -Where '8. source'
  $rs = Get-Content (Join-Path $root 'dash\src\review.cs') -Raw
  ok '8. LastJob builds the review Last() picks (not simply the newest file with a lap)' ($rs.Contains('string pick = Last(out p);') -and $rs.Contains('BuildNow(pick);'))
  ok '8. the engine takes lap 1 as the subject only when no flying lap has a trace' ($rs.Contains('bool fly = lt.Lap > 1;'))
  ok '8. the corner table''s defs are labels, never sentences' ($rs.Contains('"defs\":{\"brakeM\":\"BRAKE POINT\"') -and -not $rs.Contains('metres from the line\"'))
  $ps = Get-Content (Join-Path $root 'dash\src\perf.cs') -Raw
  ok '8. perf: both last pickers use Counts (180 s)' ($ps.Contains('if (PerfJson.Counts(r)) return r;') -and $ps.Contains('if (Counts(rows[i])) return rows[i];') -and $ps.Contains('LastMinDur = 180'))
  ok '10. W11-D: /perf carries "recent" (LAST 5 RACES) beside "last", anchored at the same row' ($ps.Contains('sb.Append(",\"recent\":").Append(RecentJson(Recent(rows, last, RecentN)));') -and $ps.Contains('public const int RecentN = 5;'))
  ok '8. P4: RIG''s LAST RACE asks Review.Last first (one definition of "last"); Counts drops a Race row with one lap or none' ($ps.Contains('string f = Review.Last(out pending);') -and $ps.Contains('if (laps >= 0 && laps <= 1) return false;'))
  # S2 (findings-pass-5 items 1 and 7): the Doctor, the phone's LAST SESSION and /analysis/session?id=last follow Review.Last too
  ok '9. S2: the Doctor''s Perf.LastSession asks Review.Last and hands its file to the picker (REVIEW''s file first, pending while it has no report)' ($ps -match 'string f = Review\.Last\(out p\); if \(f != null\) pick = Path\.GetFileName\(f\);' -and $ps -match 'return LastSession\(rows, files, simBusy, pick, out pending\);' -and $ps -match 'if \(pf != null && \(pr == null \|\| pr\.Size != pf\.Size\)\)')
  $dc = Get-Content (Join-Path $root 'dash\src\data.cs') -Raw; $sr = Get-Content (Join-Path $root 'dash\src\sessionreview.cs') -Raw; $ph = Get-Content (Join-Path $root 'dash\www\phone\app.js') -Raw
  ok '9. S2: GET /sessions carries "last" (Review.Last''s file name, worked out before the lock); id=last on /analysis/session is LastForReview' ($dc -match 'string lf = Review\.Last\(out lp\); if \(lf != null\) lastPick = Path\.GetFileName\(lf\);' -and $dc.IndexOf('Review.Last(out lp)') -lt $dc.IndexOf('lock (gate)', $dc.IndexOf('public static string SessionsJson()')) -and $dc -match '\.Append\(",\\"last\\":"\)\.Append\(lastPick == null \? "null" : Json_\.S\(lastPick\)\)' -and $sr -match 'id == "last" \? LastForReview\(dir\) : ResolveFile\(id\)')
  ok '9. S2: the phone''s LAST SESSION is the /sessions "last" file, else (an older irdash) the newest with a lap' ($ph -match 'this\.lastFile = sj\.last \|\| ''''' -and $ph -match 'this\.sessions\.find\(x => x\.file === this\.lastFile\)\) \|\| this\.sessions\.filter\(x => this\.counts\(x\)\)\[0\]')} catch { ok 'the test ran' $false $_.Exception.Message }
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
"review-last: $script:pass ok, $script:fail FAIL"
if ($script:fail) { exit 1 }
