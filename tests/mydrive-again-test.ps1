# mydrive-again-test.ps1 - offline: /mydrive's again {ok, car, track, trackShort, at} (dash\src\aiagain.cs + MyDrive.AgainJson, W9-C).
# The rule is HOME's aiAgain() (dash\www\app\pages\home.js) ported 1:1; this runs its cases true and false, and checks the
# field's shape in mydrive.cs and that the page's own rule is still the one ported (a change in either makes this fail).
#   powershell -ExecutionPolicy Bypass -File tests\mydrive-again-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ("mydrive-again-" + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null
$script:pass = 0; $script:fail = 0
function Check($what, $cond) { if ($cond) { $script:pass++; "  ok   $what" } else { $script:fail++; "  FAIL $what" } }
'mydrive again test'
& $csc /nologo /target:exe "/out:$tmp\dump.exe" /r:System.dll /r:System.Core.dll /r:System.Web.Extensions.dll (Join-Path $root 'dash\src\aiagain.cs') (Join-Path $root 'dash\src\officialcore.cs') (Join-Path $PSScriptRoot 'mydrive-again-dump.cs')
Check 'aiagain.cs + officialcore.cs compile (C# 5, Windows csc)' ($LASTEXITCODE -eq 0)
$o = @{}; foreach ($l in @(& "$tmp\dump.exe")) { $k, $v = $l -split '=', 2; $o[$k] = $v }
function Is($name, $want, $what) { Check $what ($o[$name] -eq $(if ($want) { 'True' } else { 'False' })) }
Is 'fresh' $true 'ok: an AI weekend 2 h old, nothing since'
Is 'noCar' $false 'not ok: no car'
Is 'noTrack' $false 'not ok: no track'
Is 'noAt' $false 'not ok: no time'
Is 'twelveHours' $false 'not ok: 12 h old'
Is 'justUnderTwelve' $true 'ok: just under 12 h'
Is 'future' $false 'not ok: the time is in the future'
Is 'failedSince' $false 'not ok: a failed run since'
Is 'failedBefore' $true 'ok: a failure before the weekend does not count'
Is 'doneSince' $true 'ok: a finished run since is no failure'
Is 'testDriveSince' $false 'not ok: a Test Drive since'
Is 'testDriveBefore' $true 'ok: a Test Drive before the weekend'
Is 'raceSameTrackGrace' $true 'ok: its own race file two minutes in at the same track'
Is 'raceSameTrackLate' $false 'not ok: a race at the same track more than two minutes later'
Is 'raceOtherTrack' $false 'not ok: a library race at another track since'
Is 'raceBefore' $true 'ok: a race before the weekend'
Is 'officialIn8' $true 'official: a race in 8 minutes'
Is 'officialIn11' $false 'official: 11 minutes is not soon'
Is 'officialPast' $false 'official: one that started is not soon'
Is 'officialHisRow' $true 'official: his row inside ten minutes (another row is not his)'
Is 'officialNotHis' $false 'official: a row that is not his is ignored'
Is 'officialNotLoaded' $false 'official: schedule not loaded'
Is 'officialBad' $false 'official: unreadable answer'
$md = Get-Content (Join-Path $root 'dash\src\mydrive.cs') -Raw
Check '/mydrive carries again {ok, car, track, trackShort, at}' (($md -match '\\"again\\"') -and ($md -match '\\"ok\\":true,\\"car\\"') -and ($md -match '\\"trackShort\\"') -and ($md -match '\\"ok\\":false,\\"car\\":\\"\\",\\"track\\":\\"\\",\\"trackShort\\":\\"\\",\\"at\\":0'))
Check 'no session now and no official race inside ten minutes are checked' (($md -match 'RigState\.SessionOn\) return none') -and ($md -match 'AiAgain\.OfficialSoon'))
$homeJs = Get-Content (Join-Path $root 'dash\www\app\pages\home.js') -Raw -Encoding UTF8
Check 'home.js still has the rule that was ported (12 h, 60 s future, run failed, last, races grace 120000)' (($homeJs -match 'AGAIN_MS = 12 \* 3600000') -and ($homeJs -match 'ai\.at > nowMs \+ 60000') -and ($homeJs -match "run\.phase === 'failed'") -and ($homeJs -match 'r\.startMs > ai\.at \+ 120000'))
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
"mydrive again: $script:pass ok, $script:fail FAIL"
if ($script:fail -gt 0) { exit 1 }
