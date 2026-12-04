# cpu-growth-test.ps1 - offline (card O1, item 7): the top screen's cost must not grow with the length of a drive.
# The perf sampler's own data (data\perf-procs.tsv, 2026-11-25 .. 12-03): irdash stays at 4-6 % of a core in every drive, but the dashboard
# browser climbs with time on track in one sim run (4 % in a 10-sample drive, 10-11 % at 140-165 samples, 18.8 % in the 218-sample race of
# 12-03) and only drops after a page reload. So the cost is in the page, and this test drives the REAL shell and race screen (headless Chrome)
# through a simulated 60-minute session from the pretend irdash (tests\tools\pretend-irdash.ps1: the 12 Nov race .ibt at 20x, looped,
# never port 8199), and measures the page itself over the drive (Chrome's own counters, Performance.getMetrics):
#   main-thread task time per wall second, script time, DOM nodes, event listeners, documents, JS heap after a garbage collection.
#   The last window may not cost more than the first (25 % margin for noise), and nodes / listeners / documents may not grow at all.
# Fast mode (-Minutes 60 at 20x = 3 wall minutes). Nothing touches irdash, the sim or Peter's screens (headless, its own profile).
#   powershell -ExecutionPolicy Bypass -File tests\cpu-growth-test.ps1 [-Minutes 60]
param([int]$Minutes = 60, [int]$Speed = 20)
. (Join-Path $PSScriptRoot 'guard.ps1')
Assert-RigFree
try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $PSScriptRoot 'tools'
. (Join-Path $tools 'cdp-lib.ps1')
$script:pass = 0; $script:fail = 0
function ok($what, $cond, $why = '') { if ($cond) { $script:pass++; "  ok    $what" } else { $script:fail++; "  FAIL  $what $why" } }
function Get-J($u) { try { Invoke-RestMethod -Uri $u -TimeoutSec 5 } catch { $null } }
$port = 8331
$ibt = @((Join-Path $root 'tests\fixtures\race-12nov.ibt'), (Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $root))) 'tests\fixtures\race-12nov.ibt')) | Where-Object { Test-Path $_ } | Select-Object -First 1
'CPU over a long drive: the top screen (shell + race screen) on a simulated session'
if (-not $ibt) { '  skip tests\fixtures\race-12nov.ibt is not here (tests\tools-test.ps1 builds it)'; "0 ok, 0 FAIL"; exit 0 }
try {
  & (Join-Path $tools 'pretend-irdash.ps1') -Port $port -Stop | Out-Null
  $null = & (Join-Path $tools 'pretend-irdash.ps1') -Port $port -Ibt $ibt -Speed $Speed -Www (Join-Path $root 'dash\www') -Loop
  $null = Get-J ("http://localhost:$($port + 1)/__push?part=rig&json=" + [uri]::EscapeDataString('{"driving":true,"sessionOn":true,"simRunning":true,"online":true}'))
  Cdp-Open "http://localhost:$port/app/index.html?intro=0" -Port 9398
  $racing = 'window.ShellRace && ShellRace.on && !document.getElementById("raceHost").hidden'
  ok 'the shell is up and the race screen covers it (rig.driving, fresh frames from the replay)' (Wait-Until $racing 20)
  ok 'the race page draws in its frame' (Wait-Until '(() => { const w = document.getElementById("raceFrame").contentWindow; return !!(w.RacePage && w.RacePage.v); })()' 10)
  $null = Cdp 'Performance.enable' @{ timeDomain = 'threadTicks' }
  function Metrics {
    $null = Cdp 'HeapProfiler.collectGarbage' @{}
    $m = @{}; foreach ($x in (Cdp 'Performance.getMetrics' @{}).result.metrics) { $m[$x.name] = [double]$x.value }
    $m['wall'] = [double](Get-Date).Ticks / 1e7
    $m['sim'] = [double](Cdp-Eval '(() => { const v = document.getElementById("raceFrame").contentWindow.RacePage.v; return v ? v.SessionTime : -1; })()')
    return $m
  }
  $wallSec = [math]::Ceiling($Minutes * 60 / $Speed)
  $win = [math]::Max(20, [math]::Floor($wallSec / 6))
  Start-Sleep -Seconds 10        # the first seconds load the map and the session: not a fair "first window"
  $marks = @(Metrics)
  $t0 = Get-Date
  while (((Get-Date) - $t0).TotalSeconds -lt $wallSec) { Start-Sleep -Seconds $win; $marks += Metrics }
  $rows = @()
  for ($i = 1; $i -lt $marks.Count; $i++) {
    $a = $marks[$i - 1]; $b = $marks[$i]; $dt = $b.wall - $a.wall
    $rows += [pscustomobject]@{ n = $i; task = [math]::Round(1000 * ($b.TaskDuration - $a.TaskDuration) / $dt, 1); script = [math]::Round(1000 * ($b.ScriptDuration - $a.ScriptDuration) / $dt, 1)
      layout = [math]::Round(1000 * ($b.LayoutDuration - $a.LayoutDuration) / $dt, 1); style = [math]::Round(1000 * ($b.RecalcStyleDuration - $a.RecalcStyleDuration) / $dt, 1)
      nodes = $b.Nodes; listeners = $b.JSEventListeners; docs = $b.Documents; heapMb = [math]::Round($b.JSHeapUsedSize / 1MB, 1); simMin = [math]::Round(($b.sim) / 60, 1) }
  }
  '  info  window  task ms/s  script ms/s  layout  style  nodes  listeners  docs  heap MB  sim time (min)'
  foreach ($r in $rows) { '  info  {0,6}  {1,9}  {2,11}  {3,6}  {4,5}  {5,5}  {6,9}  {7,4}  {8,7}  {9}' -f $r.n, $r.task, $r.script, $r.layout, $r.style, $r.nodes, $r.listeners, $r.docs, $r.heapMb, $r.simMin }
  $first = $rows[0]; $last = $rows[-1]; $m0 = $marks[0]; $mN = $marks[-1]
  ok "a simulated drive of $Minutes minutes ran ($($rows.Count) windows of $win s at ${Speed}x)" ($rows.Count -ge 4)
  ok "main-thread time per second does not climb: first $($first.task) ms/s, last $($last.task) ms/s (at most +25 %)" ($last.task -le [math]::Max($first.task * 1.25, $first.task + 3))
  ok "script time per second does not climb: first $($first.script), last $($last.script) ms/s" ($last.script -le [math]::Max($first.script * 1.25, $first.script + 2))
  ok "DOM nodes do not grow ($($m0.Nodes) -> $($mN.Nodes))" ($mN.Nodes -le $m0.Nodes * 1.02 + 20)
  ok "event listeners do not grow ($($m0.JSEventListeners) -> $($mN.JSEventListeners))" ($mN.JSEventListeners -le $m0.JSEventListeners + 2)
  ok "documents (frames) do not grow ($($m0.Documents) -> $($mN.Documents))" ($mN.Documents -le $m0.Documents)
  ok "the JS heap after a collection does not keep growing ($([math]::Round($m0.JSHeapUsedSize / 1MB, 1)) -> $([math]::Round($mN.JSHeapUsedSize / 1MB, 1)) MB)" ($mN.JSHeapUsedSize -le $m0.JSHeapUsedSize * 1.3 + 2MB)
  ok 'no script errors on the page' ($script:cdp.errors.Count -eq 0) ($script:cdp.errors -join ' | ')
} catch {
  $script:fail++; "  FAIL  the test stopped: $($_.Exception.Message) ($($_.InvocationInfo.PositionMessage))"
} finally {
  try { Cdp-Close } catch { }
  & (Join-Path $tools 'pretend-irdash.ps1') -Port $port -Stop | Out-Null
}
"$script:pass ok, $script:fail FAIL"
if ($script:fail -gt 0) { exit 1 }
