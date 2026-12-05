# worktree-guard-test.ps1 - W20-A: tests find the live root; a suite that would call the live irdash's /api/do from a worktree
# paddock-offline: the stand-in suites below carry 8199 text only to be refused or let through; nothing here sends to the live irdash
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
Assert-RigFree -Where '4. W43-B2: the guard at the moment of sending (a seam stands in for the real cmdlet; nothing is sent)'
$g = ('. "' + (Join-Path $PSScriptRoot 'guard.ps1') + '"' + "`r`n" + '$global:PaddockRealSend = { $global:sent++; "SENT" }' + "`r`n" + '$global:sent = 0' + "`r`n" + 'function T($n, [scriptblock]$s) { try { $r = & $s; "$n=$r sent=$($global:sent)" } catch { "$n=THROW:$($_.Exception.Message) sent=$($global:sent)" }; $global:sent = 0 }' + "`r`n")
$cases = @(
  ('T a { Invoke-WebRequest "http://127.0.0.1:8199/api/' + 'do?c=x" }'),
  ('T b { Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:8199/api/guest/' + 'do?c=on" }'),
  ('T c { Invoke-WebRequest "http://127.0.0.1:8199/state" }'),
  ('T d { Invoke-RestMethod "http://localhost:8199/api/library" -TimeoutSec 5 }'),
  ('T e { Invoke-WebRequest "http://127.0.0.1:8299/api/' + 'do?c=x" }'),
  ('T f { Invoke-RestMethod -Method POST "http://127.0.0.1:8299/api/' + 'do" }'),
  ('T g { Invoke-RestMethod -Method POST -Uri "http://127.0.0.1:8199/doctor" }'),
  ('T h { Invoke-RestMethod "http://[::1]:8199/api/' + 'keymsg?x=1" }'),
  ('T i { Invoke-WebRequest "http://example.com:8199/api/' + 'do" }'),
  ('T j { Invoke-WebRequest "http://localhost:8199/v2/home.html" }'),
  ('T k { iwr "http://localhost:8199/api/' + 'do?c=x" }')
)
$run = { param($env1) $o = @{}
  $tmp = Join-Path $env:TEMP 'wtguard-b2.ps1'
  Set-Content $tmp ($g + ($cases -join "`r`n")) -Encoding ASCII
  $r = (@(& $ps -NoProfile -ExecutionPolicy Bypass -File $tmp 2>&1 | ForEach-Object { "$_" })) -join "`n"
  Remove-Item $tmp -ErrorAction SilentlyContinue; $r }
$env:PADDOCK_PRETEND_WORKTREE = '1'; $env:PADDOCK_GUARD_THROW = '1'
try {
  $o = & $run
  Check 'a: Invoke-WebRequest to :8199/api/do throws the NOT RUN line before the real cmdlet (sent=0)' ($o -match 'a=THROW:NOT RUN: worktree \(a live send was refused: GET /api/do\?c=x\) sent=0')
  Check 'b: -Uri and the guest route are refused too' ($o -match 'b=THROW:NOT RUN: worktree \(a live send was refused: GET /api/guest/do\?c=on\) sent=0')
  Check 'c: GET :8199/state passes (reaches the real cmdlet)' ($o -match 'c=SENT sent=1')
  Check 'd: GET :8199/api/library by Invoke-RestMethod passes' ($o -match 'd=SENT sent=1')
  Check 'e: anything on :8299 passes' ($o -match 'e=SENT sent=1')
  Check 'f: a POST to :8299 passes' ($o -match 'f=SENT sent=1')
  Check 'g: Invoke-RestMethod -Method POST to :8199 is refused' ($o -match 'g=THROW:NOT RUN: worktree \(a live send was refused: POST /doctor\) sent=0')
  Check 'h: [::1]:8199 is the live port too' ($o -match 'h=THROW:NOT RUN: worktree \(a live send was refused: GET /api/keymsg')
  Check 'i: another host passes' ($o -match 'i=SENT sent=1')
  Check 'j: a static page on :8199 passes' ($o -match 'j=SENT sent=1')
  Check 'k: the alias iwr is caught too' ($o -match 'k=THROW:NOT RUN: worktree')
  Remove-Item Env:\PADDOCK_GUARD_THROW -ErrorAction SilentlyContinue
  # without the throw seam: the line is printed and the suite exits 3
  $f = Join-Path $env:TEMP 'wtguard-b2x.ps1'
  Set-Content $f ($g + ('Invoke-WebRequest "http://127.0.0.1:8199/api/' + 'do?c=x"') + "`r`n" + '"stand-in ran"') -Encoding ASCII
  $o5 = (@(& $ps -NoProfile -ExecutionPolicy Bypass -File $f 2>&1 | ForEach-Object { "$_" })) -join "`n"; $c5 = $LASTEXITCODE
  Check 'a refused send prints the NOT RUN line, stops the suite and exits 3' ($o5 -match 'NOT RUN: worktree \(a live send was refused' -and $o5 -notmatch 'stand-in ran' -and $c5 -eq 3)
  # with the lead's switch nothing is shadowed (checked by command type only: no request is made, this suite never sends to :8199)
  $env:PADDOCK_LIVE_FROM_WORKTREE = '1'
  $f6 = Join-Path $env:TEMP 'wtguard-b2z.ps1'
  Set-Content $f6 ('. "' + (Join-Path $PSScriptRoot 'guard.ps1') + '"' + "`r`n" + '"cmd=" + (Get-Command Invoke-WebRequest).CommandType + " " + (Get-Command Invoke-RestMethod).CommandType') -Encoding ASCII
  $o6 = (@(& $ps -NoProfile -ExecutionPolicy Bypass -File $f6 2>&1 | ForEach-Object { "$_" })) -join "`n"
  Remove-Item $f6 -ErrorAction SilentlyContinue
  Check 'the lead''s switch opens every send (the real cmdlets, not the wrappers, are in force)' ($o6 -match 'cmd=Cmdlet Cmdlet')
  Remove-Item Env:\PADDOCK_LIVE_FROM_WORKTREE -ErrorAction SilentlyContinue
  Remove-Item $f -ErrorAction SilentlyContinue
} finally {
  Remove-Item Env:\PADDOCK_PRETEND_WORKTREE -ErrorAction SilentlyContinue
  Remove-Item Env:\PADDOCK_GUARD_THROW -ErrorAction SilentlyContinue
  Remove-Item Env:\PADDOCK_LIVE_FROM_WORKTREE -ErrorAction SilentlyContinue
}
# outside a worktree nothing is shadowed
$f = Join-Path $env:TEMP 'wtguard-b2y.ps1'
Set-Content $f ($g + '"cmd=" + (Get-Command Invoke-WebRequest).CommandType') -Encoding ASCII
$prevPretend = $env:PADDOCK_PRETEND_WORKTREE
$o7 = (@(& $ps -NoProfile -ExecutionPolicy Bypass -File $f 2>&1 | ForEach-Object { "$_" })) -join "`n"
Remove-Item $f -ErrorAction SilentlyContinue
Check 'in the main checkout (not a worktree) the cmdlets are not shadowed, in a worktree they are' (($o7 -match 'cmd=Cmdlet') -or (Test-InWorktree))
# the .NET senders cannot be wrapped: the suites that use them AND name a live action stay refused by their text
foreach ($n in 'replay-test', 'share-test', 'race-field-test', 'recorder-test', 'vault-test') {
  Check "$n.ps1 (a .NET sender) is still classified as sending to the live irdash" (Test-SendsToLive (Join-Path $PSScriptRoot "$n.ps1"))
}
foreach ($n in 'friends-test', 'pbdelta-test', 'workbench-test', 'overlays-test', 'data-test', 'deck-polish-test', 'keymsg-test', 'doctor-test', 'phone-test') {
  if (Test-Path (Join-Path $PSScriptRoot "$n.ps1")) { Check "$n.ps1 is not refused by its text (the wrappers cover it at the moment of sending)" (-not (Test-SendsToLive (Join-Path $PSScriptRoot "$n.ps1"))) }
}
Check 'no .cs harness sends to 8199 (it is only an asserted string in them)' (-not (Select-String -Path (Join-Path $PSScriptRoot '*-main.cs') -Pattern 'HttpWebRequest|WebClient|HttpClient' | Where-Object { $_.Line -match '8199' }))
"worktree-guard-test: $pass ok, $fail FAIL"
exit $(if ($fail) { 1 } else { 0 })
