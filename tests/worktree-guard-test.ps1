# worktree-guard-test.ps1 - W20-A: tests find the live root; a suite that would call the live irdash's /api/do from a worktree
# stops with "NOT RUN: worktree". Offline: the pretend-worktree seam (PADDOCK_PRETEND_WORKTREE=1) is used, nothing touches the rig.
#   powershell -ExecutionPolicy Bypass -File tests\worktree-guard-test.ps1
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
$env:PADDOCK_TEST = '1'; $env:PADDOCK_KEYMSG_OFF = '1'
$pass = 0; $fail = 0
function Check($what, $ok) { if ($ok) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what" } }
$root = Split-Path -Parent $PSScriptRoot
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

Assert-RigFree -Where '1. the live root'
Check 'Get-LiveRoot returns a folder that has dash\' ((Test-Path $script:LiveRoot) -and (Test-Path (Join-Path $script:LiveRoot 'dash')))
Check 'Get-LiveRoot is this checkout or the main checkout (which has tests\guard.ps1)' ($script:LiveRoot -eq $root -or (Test-Path (Join-Path $script:LiveRoot 'tests\guard.ps1')))
Check 'the guard''s start-mark root is the live root' ($script:guardRoot -eq $script:LiveRoot)
$src = Get-Content (Join-Path $PSScriptRoot 'guard.ps1') -Raw
Check 'the guard has the refusal words' ($src.Contains("NOT RUN: worktree (live irdash is main's)"))

Assert-RigFree -Where '2. every suite routes the hook and the lock through the live root'
$bad = @()
foreach ($f in Get-ChildItem (Join-Path $PSScriptRoot '*.ps1')) {
  if ($f.Name -eq 'worktree-guard-test.ps1') { continue }
  $t = Get-Content $f.FullName -Raw
  if ($t -match 'Join-Path \$root ''dash\\(test-hook\.on|deploy\.lock)''') { $bad += $f.Name }
}
Check "no suite builds dash\test-hook.on or dash\deploy.lock from its own root ($($bad -join ', '))" ($bad.Count -eq 0)

Assert-RigFree -Where '3. pretend worktree: gallery-test sends nothing'
$env:PADDOCK_PRETEND_WORKTREE = '1'
$tmp = Join-Path $env:TEMP 'wtguard-standin.ps1'
try {
  $out = @(& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'gallery-test.ps1') -StaticOnly 2>&1 | ForEach-Object { "$_" })
  $code = $LASTEXITCODE
  Check 'gallery-test -StaticOnly prints NOT RUN: worktree' (($out -join "`n") -match "NOT RUN: worktree \(live irdash is main's\)")
  Check 'it exits 3' ($code -eq 3)
  Check 'it ran no check at all (every check follows a request to irdash)' (-not ($out | Where-Object { $_ -match '^\s+(ok|FAIL|PENDING)\s' }))
  # a suite that never calls /api/do is not refused
  $out2 = @(& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'ignore-test.ps1') 2>&1 | ForEach-Object { "$_" })
  Check 'a suite that never calls the live irdash still runs in a pretend worktree' (($out2 -join "`n") -match 'ignore-test: \d+ ok, 0 FAIL')
  # a stand-in suite that reads the hook (a live suite) and names /api/do (nothing is sent): refused, then let through by the lead's switch
  Set-Content $tmp ('. "' + (Join-Path $PSScriptRoot 'guard.ps1') + '"' + "`r`n" + 'Assert-RigFree' + "`r`n" + '$h = Join-Path $script:LiveRoot (' + "'dash\test-hook.on'" + ')' + "`r`n" + '$u = "http://127.0.0.1:8199/api/' + 'do?c=x"' + "`r`n" + '"stand-in ran"') -Encoding ASCII
  $o3 = @(& $ps -NoProfile -ExecutionPolicy Bypass -File $tmp 2>&1 | ForEach-Object { "$_" })
  Check 'a stand-in suite that reads the hook (a live suite) is refused in a pretend worktree' (($o3 -join "`n") -match 'NOT RUN: worktree' -and -not (($o3 -join "`n") -match 'stand-in ran'))
  $env:PADDOCK_LIVE_FROM_WORKTREE = '1'
  $o4 = @(& $ps -NoProfile -ExecutionPolicy Bypass -File $tmp 2>&1 | ForEach-Object { "$_" })
  Check 'PADDOCK_LIVE_FROM_WORKTREE=1 lets it through' (($o4 -join "`n") -match 'stand-in ran')
} finally {
  Remove-Item $tmp -ErrorAction SilentlyContinue
  Remove-Item Env:\PADDOCK_PRETEND_WORKTREE -ErrorAction SilentlyContinue
  Remove-Item Env:\PADDOCK_LIVE_FROM_WORKTREE -ErrorAction SilentlyContinue
}
"worktree-guard-test: $pass ok, $fail FAIL"
exit $(if ($fail) { 1 } else { 0 })
