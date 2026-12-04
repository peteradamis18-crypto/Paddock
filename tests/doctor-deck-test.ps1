# doctor-deck-test.ps1 - W11-A: the Rig Doctor leaves the Stream Deck alone while dash\deck-build.lock is fresh (findings-pass-9 finding 2).
# 2026-12-04 the add-on install stopped the app on purpose; the doctor's 45 s "gone" count and its FixStreamDeck could start it
# in the middle. Now the doctor asks the watchdog's own rule (DeckWatch.Building in dash\src\deckwatch.cs).
# OFFLINE: deckwatch.cs is compiled on its own with tests\doctor-deck-main.cs; no app is started, irdash is not touched.
#   1. the rule: no / fresh / stale lock, and the doctor's hold: nothing started, nothing counted, one log line per lock
#   2. wiring: doctor.cs and irdash.cs use that one helper and keep no age rule of their own
#   powershell -ExecutionPolicy Bypass -File tests\doctor-deck-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Section($s) { Assert-RigFree -Where $s; $s }
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }

Section '1. the rule and the doctor hold (compiled on its own)'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$tmp = Join-Path $env:TEMP ('doctor-deck-' + $PID); New-Item -ItemType Directory -Force $tmp | Out-Null
& $csc /nologo /target:exe "/out:$tmp\unit.exe" (Join-Path $root 'dash\src\deckwatch.cs') (Join-Path $PSScriptRoot 'doctor-deck-main.cs') | Out-Null
if (-not (Test-Path "$tmp\unit.exe")) { Check 'deckwatch.cs and the unit compile (C# 5)' $false }
else {
  $u = & "$tmp\unit.exe" $tmp
  foreach ($l in $u) { if ($l -match '^ok (.+)') { Check $Matches[1] $true } elseif ($l -match '^FAIL (.+)') { Check $Matches[1] $false } }
  Check 'unit run finished with no failure' (@($u | Where-Object { $_ -eq 'UNIT-DONE 0' }).Count -eq 1)
}
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue

Section '2. wiring'
$doc = [IO.File]::ReadAllText((Join-Path $root 'dash\src\doctor.cs')); $ir = [IO.File]::ReadAllText((Join-Path $root 'dash\src\irdash.cs'))
Check 'the doctor does not count the Stream Deck as gone while the lock is fresh' ($doc -match 'gone\("streamdeck", File\.Exists\(StreamDeckExe\) && !Running\("StreamDeck"\) && !DeckWatch\.Building\(\)\)')
Check 'ApplyFixes holds the Stream Deck fix before it uses a try (hold comes before t.N++)' ($doc -match '(?s)DeckWatch\.DoctorHold\(DeckWatch\.Building\(\).*?if \(hold\) continue;.*?t\.N\+\+;')
Check 'FixStreamDeck itself returns without starting while the lock is fresh' ($doc -match '(?s)static string FixStreamDeck\(\)\s*\{\s*if \(Running\("StreamDeck"\) \|\| !File\.Exists\(StreamDeckExe\) \|\| DeckWatch\.Building\(\)\) return null;')
Check 'doctor.cs keeps no age rule of its own (no deck-build.lock, no 5-minute test)' ($doc -notmatch '"deck-build\.lock"' -and $doc -notmatch 'TotalMinutes < 5\b')
Check 'irdash.cs asks the same helper in the watchdog tick and in DeckBuilding, no copy of the rule' ($ir -match 'else if \(DeckWatch\.Building\(\)\) deckMissingSince = now;' -and $ir -match '(?s)static bool DeckBuilding\(\)\s*\{\s*return DeckWatch\.Building\(\);' -and $ir -notmatch 'GetLastWriteTime\(deckBuild\)' -and $ir -notmatch 'GetLastWriteTime\(lk\)\)\.TotalMinutes < 5')
"doctor-deck-test: $pass ok, $fail FAIL"
exit $(if ($fail) { 1 } else { 0 })
