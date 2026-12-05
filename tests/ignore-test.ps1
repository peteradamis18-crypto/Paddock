# ignore-test.ps1 - W11-A: .gitignore keeps rig-only files out of git and keeps the source files in (findings-pass-9 finding 1).
# Uses git's own `git check-ignore -q` on paths that need not exist. Offline; touches nothing on the rig.
#   powershell -ExecutionPolicy Bypass -File tests\ignore-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$root = Split-Path -Parent $PSScriptRoot
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
function Ignored($p) { Push-Location $root; try { & git check-ignore -q -- $p 2>$null; return ($LASTEXITCODE -eq 0) } finally { Pop-Location } }

Assert-RigFree -Where '1. ignored'
foreach ($p in 'dash/deploy.lock', 'dash/test-hook.on', 'dash/player-profile/Default/x', 'dash/data/review/x.json', 'dash/data/laps/x.json', 'irdeck.log.1', 'dash/irdash.log.1', 'dash/voice.key') {  # W20-A: the hook and the lock; W19-A: the TALK key file (PASTE KEY) never reaches git
  Check "ignored: $p" (Ignored $p)
}
Assert-RigFree -Where '2. kept'
foreach ($p in 'dash/maps/t1-roadatlanta.json', 'overlays/presets/race.json', 'dash/www/app/pages/home.js', 'dash/src/doctor.cs', 'tests/ignore-test.ps1') {
  Check "not ignored: $p" (-not (Ignored $p))
}
"ignore-test: $pass ok, $fail FAIL"
exit $(if ($fail) { 1 } else { 0 })
