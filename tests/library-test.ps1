# library-test.ps1 - offline: the RACES library (W1-1, dash\src\library.cs): SessionIndex + Library.
#   1. the index (newest first, IsRace, Best from the sidecar, markers)   2. trash and undo   3. retention (and nothing while a session is on)
#   4. free up space   5. storage maths   6. the /api/library and /deck/summary JSON contract   7. thumbnails (RecMock), yielding to a session
#   8. source checks: the routes and the deck part are wired in irdash.cs
#   9. W1-4 SHARE TO YOUTUBE: raceshare (queued from the press, cut by the pretend ffmpeg, YouTube.Enqueue with title/description/privacy),
#      never twice, the cut tidy, a failed cut, ytprivacy / yttemplate / ytsignin, the five titles, storage.freeUp
#  13. W14-D: two incident cuts in one second (one clip job, a refused same-name job, a clip that never comes) still end with the
#      session file   14. a nameless recovered session is named from a pretend .ibt; kept = kept for good, keptBy peter / auto
#  15. W17-F: pace.median (his median clean lap from the review cache row) and cleanLaps / totalLaps on the race item
# A throw-away exe built from dash\src (the build.ps1 list) + tests\library-main.cs runs in tests\library-scratch\bin against a scratch
# vault of 1-KB pretend videos with real schema-2 sidecars. Nothing touches irdash, Peter's vault or any app.
#   powershell -ExecutionPolicy Bypass -File tests\library-test.ps1 [-Only 2,3] [-Keep]
param([string]$Only = '', [switch]$Keep)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what $why" } }
function Section($t) { Assert-RigFree -Where $t; $t }
$scratch = Join-Path $PSScriptRoot 'library-scratch'
$bin = Join-Path $scratch 'bin'
Remove-Item $scratch -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $bin | Out-Null

$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$buildList = Get-Content (Join-Path $root 'dash\build.ps1') -Raw
$srcs = @([regex]::Matches($buildList, '"\$d\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('dash\src\' + $_.Groups[1].Value) }) +
        @([regex]::Matches($buildList, '"\.\.\\src\\([A-Za-z0-9_]+\.cs)"') | ForEach-Object { Join-Path $root ('src\' + $_.Groups[1].Value) }) +
        @((Join-Path $PSScriptRoot 'library-main.cs'))
$harness = Join-Path $bin 'library-harness.exe'

'W1-1 the RACES library: SessionIndex + Library'
try {
  Section 'Section 0. the harness'
  $cout = & $csc /nologo /target:exe /platform:anycpu /main:IRDash.LibraryMain "/out:$harness" /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Management.dll /r:System.Web.Extensions.dll /r:System.IO.Compression.dll /r:System.Security.dll @srcs 2>&1 | Out-String
  ok 'the harness (dash\src + tests\library-main.cs) compiles' (Test-Path $harness) ($cout | Select-String 'error' | Out-String)
  if (-not (Test-Path $harness)) { throw 'no harness' }

  Section 'Sections 1-7. the library (one run of the harness)'
  $argList = @(); if ($Only) { $argList = @($Only) }
  $sp = @{ FilePath = $harness; NoNewWindow = $true; PassThru = $true }; if ($argList.Count -gt 0) { $sp.ArgumentList = $argList }
  $p = Start-Process @sp -RedirectStandardOutput (Join-Path $scratch 'out.txt') -RedirectStandardError (Join-Path $scratch 'err.txt')
  $p.PriorityClass = 'BelowNormal'
  if (-not $p.WaitForExit(180000)) { try { $p.Kill() } catch { }; ok 'the harness finished within 3 minutes' $false }
  $lines = @(Get-Content (Join-Path $scratch 'out.txt'))
  foreach ($l in $lines) { if ($l -match '^ok (.*)') { ok $Matches[1] $true } elseif ($l -match '^FAIL (.*)') { ok $Matches[1] $false } elseif ($l -match '^-- ') { $l } }
  ok 'the harness ran to the end' ($lines -contains 'DONE') (Get-Content (Join-Path $scratch 'err.txt') -Raw)

  Section 'Section 8. source checks (wiring)'
  $ir = Get-Content (Join-Path $root 'dash\src\irdash.cs') -Raw
  $rs = Get-Content (Join-Path $root 'dash\src\rigstate.cs') -Raw
  $va = Get-Content (Join-Path $root 'dash\src\vault.cs') -Raw
  $rc = Get-Content (Join-Path $root 'dash\src\recorder.cs') -Raw
  # W58: the share toasts and key messages are labels (voice keeps its own spoken sentences)
  $lbw = Get-Content (Join-Path $root 'dash\src\library.cs') -Raw
  $vcs = Get-Content (Join-Path $root 'dash\src\voice.cs') -Raw
  ok 'W58 8. the share messages are labels: SIGN IN FIRST, ALREADY WAITING, ON YOUTUBE ALREADY, NOTHING TO SHARE, TALK FIRST + NO COMMENTARY' ($lbw.Contains('res.Say = "SIGN IN FIRST";') -and $lbw.Contains('MsgWaiting = "ALREADY WAITING"') -and $lbw.Contains('MsgAlready = "ON YOUTUBE ALREADY"') -and $lbw.Contains(': "NOTHING TO SHARE";') -and $lbw.Contains('MsgCommentary = "TALK FIRST" + Mid + "NO COMMENTARY"'))
  ok 'W58 8. SHARING 1 (and the count already on YouTube when both)' ($lbw.Contains('"SHARING " + res.Started + (res.Already > 0 ? Mid + res.Already + " ON YOUTUBE" : "")'))
  ok 'W58 8. no old sentence is left in the share answers' (-not ($lbw -cmatch 'Sign in to YouTube first|Already waiting for YouTube|Talk over the race first|"Nothing to share"'))
  ok 'W58 8. voice keeps its own spoken sentences (it never reads the share answer)' ($vcs.Contains('p.Say = "Sharing the last race."') -and $vcs.Contains('p.Say = "Sharing the highlights."') -and -not $vcs.Contains('res.Say') -and -not $vcs.Contains('MsgAlready'))
  ok 'W58 8. the deck gets the sim''s last close (simClosedMs) in both lists, set when a session ends' ((([regex]::Matches($lbw, 'simClosedMs')).Count -ge 2) -and $ir.Contains('Library.SimClosedMs ='))
  ok '8. /deck/summary''s races part comes from Library.DeckJson' ($ir.Contains('StateBuilder.AddDeck("races", 30000, StateBuilder.RacesStamp, Library.DeckJson);') -and -not $ir.Contains('AddDeck("races", 10000, Recorder.RacesJson)'))
  ok '8. GET /api/library and /api/library/thumb are routed' ($ir.Contains('path == "/api/library")') -and $ir.Contains('path == "/api/library/thumb"') -and $ir.Contains('"Cache-Control: max-age=86400'))
  ok '8. /api/do sends the library commands to Library.Do after the session guard' ($ir -match '(?s)Gate\.GuardDo\(dc, da\).*if \(Library\.Handles\(dc\)\)')
  ok '8. Library.Start runs at start-up after the recorder' ($ir -match '(?s)Recorder\.Init\(RootDir\); Recorder\.Start\(\);.*Library\.Start\(\);')
  ok '8. racedelete and /api/rec/delete trash instead of deleting for good' ($va.Contains('Library.TrashOne(a) == "DELETED"') -and $va.Contains('Library.TrashOne(Q(q, "id"))') -and -not $va.Contains('Recorder.Delete('))
  $lb = Get-Content (Join-Path $root 'dash\src\library.cs') -Raw
  ok '8. O1: Library.Start queues the old-blip purge on the Jobs queue (never in a session), once' ($lb -match '(?s)public static void Start\(\).{0,400}Jobs\.Routine\("library blips", delegate \{ PurgeBlips\(\); \}\)')
  ok '8. W37-A: Library.Start starts the sliced scan; the thumbnails and packs wait for it to end' ($lb -match '(?s)public static void Start\(\).{0,600}StartScan\(\);' -and $lb -match 'if \(Jobs\.Free && SessionIndex\.ScanDone && ThumbsMissing\(\)\) QueueThumbs\(\);')
  ok '8. W37-A: the scan thread is BelowNormal, one session a slice with a pause, waits for Jobs.Free before each' ($lb -match 't\.Priority = ThreadPriority\.BelowNormal;' -and $lb -match '(?s)foreach \(RecSess s in all\)\s*\{\s*while \(!Jobs\.Free\) Thread\.Sleep\(1000\);.*?SessionIndex\.ScanOne\(s\);.*?Thread\.Sleep\(ScanPauseMs\);')
  ok '8. W37-A: the first page and the RACES feed tell the scan it may begin' ($ir -match 'Encoding\.UTF8\.GetBytes\(Library\.Json\(\)\), "Access-Control-Allow-Origin: \*\\r\\n"\); Library\.PageServed\(\); return; \}' -and $ir -match 'Versioned\(Encoding\.UTF8\.GetString\(fb\), ver\)\); Library\.PageServed\(\); \}')
  ok '8. O1: the purge trashes (MoveToTrash), never deletes for good, and logs one line naming how many' ($lb -match '(?s)internal static int PurgeBlips\(\).{0,900}MoveToTrash\(s\.Id, out moved\).{0,300}moved to the trash at start-up' -and $lb -match 'Recorder\.IsBlip\(s\.Duration, counted, false, false\)')
  ok '8. the guarded list has the four new commands' ($rs.Contains('"racetrash", "raceundo", "raceempty", "racefree"'))
  ok '8. the recorder''s count/budget rule runs only in its sandbox now' ($rc.Contains('if (testOn) lock (gate)') -and $rc.Contains('testOn && guard < 1000'))
} finally {
  if (-not $Keep) { Remove-Item $scratch -Recurse -Force -ErrorAction SilentlyContinue }
}
"`n$($script:pass) ok, $($script:fail) FAIL"
if ($script:fail -gt 0) { exit 1 }
